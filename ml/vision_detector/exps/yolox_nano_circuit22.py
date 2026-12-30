#!/usr/bin/env python3
"""Custom YOLOX-Nano experiment for Circuit Vision v1 (22 classes, 640x640).

CRITICAL NO-FLIP GUARANTEE:
  - `flip_prob = 0.0` in TrainTransform
  - `NoFlipMosaicDetection` overrides `MosaicDetection.mixup()` so its internal
    hardcoded `FLIP = random.uniform(0, 1) > 0.5` is ALWAYS disabled (`False`).
  - No vertical flip exists anywhere in the pipeline.
  - Rotation augmentation is bounded by `degrees = 8.0` (<= 10 deg).
  - `mosaic_scale = (0.5, 1.5)` avoids shrinking tiny +/- and arrow heads below legibility.
"""

from __future__ import annotations

import os
import random
from pathlib import Path

import cv2
import numpy as np
import torch
import torch.nn as nn
from pycocotools.coco import COCO

from yolox.data import COCODataset, TrainTransform, ValTransform
from yolox.data.datasets.coco import remove_useless_info
from yolox.data.datasets.datasets_wrapper import Dataset
from yolox.data.datasets.mosaicdetection import MosaicDetection
from yolox.exp import Exp as BaseExp
from yolox.utils import adjust_box_anns

DETECTOR_ROOT = Path(__file__).resolve().parent.parent


class SplitCOCODataset(COCODataset):
    """COCODataset variant matching `<data_dir>/<split>/annotations_coco.json` layout."""

    def __init__(
        self,
        data_dir=None,
        json_file="annotations_coco.json",
        name="train",
        img_size=(640, 640),
        preproc=None,
        cache=False,
    ):
        Dataset.__init__(self, img_size)
        self.data_dir = data_dir
        self.json_file = json_file
        ann_path = os.path.join(self.data_dir, name, self.json_file)
        self.coco = COCO(ann_path)
        remove_useless_info(self.coco)
        self.ids = self.coco.getImgIds()
        self.class_ids = sorted(self.coco.getCatIds())
        cats = self.coco.loadCats(self.coco.getCatIds())
        self._classes = tuple([c["name"] for c in cats])
        self.imgs = None
        self.name = name
        self.img_size = img_size
        self.preproc = preproc
        self.annotations = self._load_coco_annotations()
        self._ram_imgs = None
        if name == "train" and os.environ.get("CIRCUIT_RAM_CACHE", "0") == "1":
            self._preload_ram_images()
        elif cache:
            self._cache_images()

    def _preload_ram_images(self):
        from concurrent.futures import ThreadPoolExecutor
        from loguru import logger as _logger

        _logger.info(f"Preloading {len(self.ids)} resized '{self.name}' images into RAM...")
        with ThreadPoolExecutor(max_workers=8) as ex:
            self._ram_imgs = list(ex.map(self.load_resized_img, range(len(self.ids))))
        n_mb = sum(im.nbytes for im in self._ram_imgs) / (1024 * 1024)
        _logger.info(f"RAM cache ready: {len(self._ram_imgs)} images ({n_mb:.1f} MB)")

    def pull_item(self, index):
        if self._ram_imgs is not None:
            id_ = self.ids[index]
            res, img_info, _, _ = self.annotations[index]
            return self._ram_imgs[index].copy(), res.copy(), img_info, np.array([id_])
        return super().pull_item(index)


class NoFlipMosaicDetection(MosaicDetection):
    """MosaicDetection subclass with horizontal & vertical flips strictly disabled."""

    def mixup(self, origin_img, origin_labels, input_dim):
        jit_factor = random.uniform(*self.mixup_scale)
        # FLIP is hard-disabled (upstream YOLOX 0.3.0 ignores flip_prob here!).
        cp_labels = []
        while len(cp_labels) == 0:
            cp_index = random.randint(0, self.__len__() - 1)
            cp_labels = self._dataset.load_anno(cp_index)
        img, cp_labels, _, _ = self._dataset.pull_item(cp_index)

        if len(img.shape) == 3:
            cp_img = np.ones((input_dim[0], input_dim[1], 3), dtype=np.uint8) * 114
        else:
            cp_img = np.ones(input_dim, dtype=np.uint8) * 114

        cp_scale_ratio = min(input_dim[0] / img.shape[0], input_dim[1] / img.shape[1])
        resized_img = cv2.resize(
            img,
            (int(img.shape[1] * cp_scale_ratio), int(img.shape[0] * cp_scale_ratio)),
            interpolation=cv2.INTER_LINEAR,
        )

        cp_img[
            : int(img.shape[0] * cp_scale_ratio), : int(img.shape[1] * cp_scale_ratio)
        ] = resized_img

        cp_img = cv2.resize(
            cp_img,
            (int(cp_img.shape[1] * jit_factor), int(cp_img.shape[0] * jit_factor)),
        )
        cp_scale_ratio *= jit_factor

        origin_h, origin_w = cp_img.shape[:2]
        target_h, target_w = origin_img.shape[:2]
        padded_img = np.zeros(
            (max(origin_h, target_h), max(origin_w, target_w), 3), dtype=np.uint8
        )
        padded_img[:origin_h, :origin_w] = cp_img

        x_offset, y_offset = 0, 0
        if padded_img.shape[0] > target_h:
            y_offset = random.randint(0, padded_img.shape[0] - target_h - 1)
        if padded_img.shape[1] > target_w:
            x_offset = random.randint(0, padded_img.shape[1] - target_w - 1)
        padded_cropped_img = padded_img[
            y_offset : y_offset + target_h, x_offset : x_offset + target_w
        ]

        cp_bboxes_transformed_np = adjust_box_anns(
            cp_labels[:, :4].copy(), cp_scale_ratio, 0, 0, origin_w, origin_h
        )
        cp_bboxes_transformed_np[:, 0::2] = np.clip(
            cp_bboxes_transformed_np[:, 0::2] - x_offset, 0, target_w
        )
        cp_bboxes_transformed_np[:, 1::2] = np.clip(
            cp_bboxes_transformed_np[:, 1::2] - y_offset, 0, target_h
        )

        cls_labels = cp_labels[:, 4:5].copy()
        labels = np.hstack((cp_bboxes_transformed_np, cls_labels))
        origin_labels = np.vstack((origin_labels, labels))
        origin_img = origin_img.astype(np.float32)
        origin_img = 0.5 * origin_img + 0.5 * padded_cropped_img.astype(np.float32)
        return origin_img.astype(np.uint8), origin_labels


class Exp(BaseExp):
    def __init__(self):
        super().__init__()
        # YOLOX-Nano architecture
        self.depth = 0.33
        self.width = 0.25
        self.act = "silu"

        # Spec contract: 22 classes, 640x640 top-left letterbox (pad 114, BGR 0..255)
        self.num_classes = 22
        self.input_size = (640, 640)
        self.test_size = (640, 640)
        self.random_size = (16, 24)  # 512..768 multiscale multiples of 32 (centered on 640)
        self.multiscale_range = 3

        # Dataset & output paths via env vars (no hardcoded machine-specific paths)
        default_data = DETECTOR_ROOT / "data_5k"
        self.data_dir = os.environ.get("CIRCUIT_DATA_DIR", str(default_data))
        self.train_ann = "annotations_coco.json"
        self.val_ann = "annotations_coco.json"
        self.test_ann = "annotations_coco.json"

        # Output directory
        self.output_dir = os.environ.get("CIRCUIT_OUTPUT_DIR", str(DETECTOR_ROOT / "runs"))
        self.exp_name = os.environ.get("CIRCUIT_EXP_NAME", "yolox_nano_circuit22_v1")

        # Augmentation guardrails (ZERO flips, <= 10 deg rotation, safe scale)
        self.mosaic_prob = 0.7
        self.mosaic_scale = (0.5, 1.5)
        self.mixup_prob = 0.5
        self.mixup_scale = (0.7, 1.3)
        self.enable_mixup = True
        self.degrees = 8.0
        self.translate = 0.08
        self.shear = 1.5
        self.flip_prob = 0.0
        self.hsv_prob = 0.8

        # Training schedule (overridden via CLI for 2-epoch smoke test)
        self.max_epoch = 80
        self.no_aug_epochs = 15
        self.warmup_epochs = 3
        self.basic_lr_per_img = 0.01 / 64.0
        self.min_lr_ratio = 0.05
        self.eval_interval = 5
        self.print_interval = 20
        self.data_num_workers = int(os.environ.get("CIRCUIT_NUM_WORKERS", "0"))
        self.max_labels = 120

        # Evaluation thresholds
        self.test_conf = 0.01
        self.nmsthre = 0.5

    def get_model(self, sublinear=False):
        def init_yolo(M):
            for m in M.modules():
                if isinstance(m, nn.BatchNorm2d):
                    m.eps = 1e-3
                    m.momentum = 0.03

        if "model" not in self.__dict__:
            from yolox.models import YOLOX, YOLOPAFPN, YOLOXHead

            in_channels = [256, 512, 1024]
            backbone = YOLOPAFPN(
                self.depth,
                self.width,
                in_channels=in_channels,
                act=self.act,
                depthwise=True,
            )
            head = YOLOXHead(
                self.num_classes,
                self.width,
                in_channels=in_channels,
                act=self.act,
                depthwise=True,
            )
            self.model = YOLOX(backbone, head)

        self.model.apply(init_yolo)
        self.model.head.initialize_biases(1e-2)
        return self.model

    def get_dataset(self, cache: bool = False):
        return SplitCOCODataset(
            data_dir=self.data_dir,
            json_file=self.train_ann,
            name="train",
            img_size=self.input_size,
            preproc=TrainTransform(
                max_labels=self.max_labels,
                flip_prob=0.0,  # Hard-coded 0.0
                hsv_prob=self.hsv_prob,
            ),
            cache=cache,
        )

    def get_data_loader(self, batch_size, is_distributed, no_aug=False, cache_img=False):
        from yolox.data import (
            DataLoader,
            InfiniteSampler,
            YoloBatchSampler,
            worker_init_reset_seed,
        )
        from yolox.utils import wait_for_the_master

        with wait_for_the_master():
            base_dataset = self.get_dataset(cache=bool(cache_img))

        dataset = NoFlipMosaicDetection(
            dataset=base_dataset,
            mosaic=not no_aug,
            img_size=self.input_size,
            preproc=TrainTransform(
                max_labels=self.max_labels,
                flip_prob=0.0,  # Hard-coded 0.0
                hsv_prob=self.hsv_prob,
            ),
            degrees=self.degrees,
            translate=self.translate,
            mosaic_scale=self.mosaic_scale,
            mixup_scale=self.mixup_scale,
            shear=self.shear,
            enable_mixup=self.enable_mixup and not no_aug,
            mosaic_prob=self.mosaic_prob,
            mixup_prob=self.mixup_prob,
        )
        self.dataset = dataset

        if is_distributed:
            batch_size = batch_size // torch.distributed.get_world_size()

        sampler = InfiniteSampler(len(self.dataset), seed=self.seed if self.seed else 0)
        batch_sampler = YoloBatchSampler(
            sampler=sampler,
            batch_size=batch_size,
            drop_last=False,
            mosaic=not no_aug,
        )
        dataloader_kwargs = {
            "num_workers": self.data_num_workers,
            "pin_memory": True,
            "batch_sampler": batch_sampler,
            "worker_init_fn": worker_init_reset_seed,
        }
        return DataLoader(self.dataset, **dataloader_kwargs)

    def get_eval_dataset(self, **kwargs):
        testdev = kwargs.get("testdev", False)
        legacy = kwargs.get("legacy", False)
        split_name = "test" if testdev else "val"
        json_file = self.test_ann if testdev else self.val_ann
        return SplitCOCODataset(
            data_dir=self.data_dir,
            json_file=json_file,
            name=split_name,
            img_size=self.test_size,
            preproc=ValTransform(legacy=legacy),
        )

    def get_eval_loader(self, batch_size, is_distributed, testdev=False, legacy=False):
        valdataset = self.get_eval_dataset(testdev=testdev, legacy=legacy)
        sampler = torch.utils.data.SequentialSampler(valdataset)
        return torch.utils.data.DataLoader(
            valdataset,
            batch_size=batch_size,
            sampler=sampler,
            num_workers=self.data_num_workers,
            pin_memory=True,
            drop_last=False,
        )

    def get_evaluator(self, batch_size, is_distributed, testdev=False, legacy=False):
        import contextlib
        import io
        import json
        import tempfile
        from pycocotools.cocoeval import COCOeval as PyCocoEval
        from yolox.evaluators import COCOEvaluator
        from yolox.evaluators.coco_evaluator import per_class_AP_table, per_class_AR_table

        class StandardCOCOEvaluator(COCOEvaluator):
            """Uses pure pycocotools COCOeval (avoids FastCOCOEvalOp MSVC JIT build on Windows)."""

            def evaluate_prediction(self, data_dict, statistics):
                import torch as _t
                from loguru import logger as _logger

                _logger.info("Evaluate in main process (pycocotools COCOeval)...")
                inference_time = statistics[0].item()
                nms_time = statistics[1].item()
                n_samples = statistics[2].item()
                a_infer_time = 1000 * inference_time / (n_samples * self.dataloader.batch_size)
                a_nms_time = 1000 * nms_time / (n_samples * self.dataloader.batch_size)
                info = (
                    f"Average forward time: {a_infer_time:.2f} ms, "
                    f"Average NMS time: {a_nms_time:.2f} ms, "
                    f"Average inference time: {a_infer_time + a_nms_time:.2f} ms\n"
                )
                if len(data_dict) == 0:
                    return 0, 0, info
                cocoGt = self.dataloader.dataset.coco
                _, tmp = tempfile.mkstemp(suffix=".json")
                try:
                    with open(tmp, "w", encoding="utf-8") as f:
                        json.dump(data_dict, f)
                    cocoDt = cocoGt.loadRes(tmp)
                finally:
                    try:
                        os.remove(tmp)
                    except OSError:
                        pass
                cocoEval = PyCocoEval(cocoGt, cocoDt, "bbox")
                cocoEval.evaluate()
                cocoEval.accumulate()
                redirect = io.StringIO()
                with contextlib.redirect_stdout(redirect):
                    cocoEval.summarize()
                info += redirect.getvalue()
                cat_ids = sorted(cocoGt.cats.keys())
                cat_names = [cocoGt.cats[cid]["name"] for cid in cat_ids]
                if self.per_class_AP:
                    info += "per class AP:\n" + per_class_AP_table(cocoEval, class_names=cat_names) + "\n"
                if self.per_class_AR:
                    info += "per class AR:\n" + per_class_AR_table(cocoEval, class_names=cat_names) + "\n"
                return float(cocoEval.stats[0]), float(cocoEval.stats[1]), info

        val_loader = self.get_eval_loader(batch_size, is_distributed, testdev, legacy)
        return StandardCOCOEvaluator(
            dataloader=val_loader,
            img_size=self.test_size,
            confthre=self.test_conf,
            nmsthre=self.nmsthre,
            num_classes=self.num_classes,
            testdev=testdev,
        )
