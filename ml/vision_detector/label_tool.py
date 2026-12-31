#!/usr/bin/env python3
"""Lightweight local COCO bounding-box labeling & correction tool (Tkinter + Pillow).

Uses only stdlib + already-installed packages (no extra installs).
Safety guarantees:
  - NEVER overwrites `--prelabels` (refuses to run if output == prelabels).
  - Resumes automatically from `--output` (`gt_dev27_coco.json`) if it already exists.
  - Autosaves atomically (temp file + os.replace) on every edit and image switch.
  - Honors EXIF orientation matching infer_real_photos.py.
"""

from __future__ import annotations

import argparse
import copy
import json
import os
import sys
import time
import tkinter as tk
from pathlib import Path
from tkinter import messagebox, ttk
from typing import Any

from PIL import Image, ImageOps, ImageTk

DETECTOR_ROOT = Path(__file__).resolve().parent
if str(DETECTOR_ROOT) not in sys.path:
    sys.path.insert(0, str(DETECTOR_ROOT))

from classes import CLASSES, TEXT_ID

SUBTYPE_OPTIONS: tuple[str, ...] = ("", "inductor", "capacitor", "opamp", "battery", "other")
SUBTYPE_LABELS: dict[str, str] = {
    "": "(none)",
    "inductor": "inductor",
    "capacitor": "capacitor",
    "opamp": "opamp",
    "battery": "battery",
    "other": "other",
}

FAMILY_COLORS_HEX: dict[str, str] = {
    "resistor": "#009688",
    "vsrc": "#1464DC",
    "isrc": "#009BBE",
    "dvsrc": "#A52DB4",
    "disrc": "#CD0087",
    "ground": "#199B23",
    "junction": "#E11919",
    "text": "#5F5F5F",
    "unsupported": "#FF6E00",
}

HANDLE_RADIUS = 5
HANDLE_HIT = 9
MIN_BOX_PX = 3.0


def _family_of(class_name: str) -> str:
    if class_name.startswith("resistor"):
        return "resistor"
    for prefix in ("vsrc", "isrc", "dvsrc", "disrc"):
        if class_name.startswith(prefix + "_"):
            return prefix
    return class_name


def _color_hex(class_name: str) -> str:
    return FAMILY_COLORS_HEX.get(_family_of(class_name), "#222222")


def _atomic_write_json(path: Path, payload: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(json.dumps(payload, indent=2), encoding="utf-8")
    os.replace(tmp, path)


def _load_or_init_coco(prelabels_path: Path, output_path: Path) -> tuple[dict[str, Any], bool]:
    if prelabels_path.resolve() == output_path.resolve():
        raise ValueError("--output must NOT be the same file as --prelabels!")

    if output_path.exists():
        data = json.loads(output_path.read_text(encoding="utf-8"))
        resumed = True
    else:
        if not prelabels_path.exists():
            raise FileNotFoundError(f"Prelabels file not found: {prelabels_path}")
        src = json.loads(prelabels_path.read_text(encoding="utf-8"))
        data = {
            "info": {
                "description": f"Hand-corrected GT initialized from {prelabels_path.name}",
                "version": "1",
                "source_prelabels": str(prelabels_path),
                "last_image_index": 0,
            },
            "categories": [
                {"id": cid, "name": name, "supercategory": "circuit"}
                for cid, name in enumerate(CLASSES)
            ],
            "images": [],
            "annotations": [],
        }
        for im in src.get("images", []):
            new_im = dict(im)
            new_im.setdefault("done", False)
            data["images"].append(new_im)

        cat_map = {int(c["id"]): c["name"] for c in src.get("categories", [])}
        name_to_id = {n: i for i, n in enumerate(CLASSES)}
        next_id = 1
        for ann in src.get("annotations", []):
            raw_cid = int(ann["category_id"])
            cname = cat_map.get(raw_cid, CLASSES[raw_cid])
            cid = name_to_id[cname]
            clean = {
                "id": next_id,
                "image_id": int(ann["image_id"]),
                "category_id": cid,
                "bbox": [round(float(v), 2) for v in ann["bbox"]],
                "area": round(float(ann["bbox"][2]) * float(ann["bbox"][3]), 2),
                "iscrowd": 0,
            }
            if ann.get("subtype"):
                clean["subtype"] = str(ann["subtype"])
            data["annotations"].append(clean)
            next_id += 1
        resumed = False

    # Normalize canonical categories & ensure done flag exists on every image.
    data["categories"] = [
        {"id": cid, "name": name, "supercategory": "circuit"}
        for cid, name in enumerate(CLASSES)
    ]
    data.setdefault("info", {})
    for im in data.get("images", []):
        im.setdefault("done", False)
    return data, resumed


class CircuitLabelTool(tk.Tk):
    def __init__(self, images_dir: Path, prelabels_path: Path, output_path: Path) -> None:
        super().__init__()
        self.images_dir = images_dir
        self.prelabels_path = prelabels_path
        self.output_path = output_path

        self.coco, self.resumed = _load_or_init_coco(prelabels_path, output_path)
        self.images: list[dict[str, Any]] = self.coco["images"]
        if not self.images:
            raise ValueError("COCO JSON contains 0 images.")

        self.next_ann_id = max((int(a["id"]) for a in self.coco["annotations"]), default=0) + 1
        self.cur_idx = int(self.coco["info"].get("last_image_index", 0))
        self.cur_idx = max(0, min(self.cur_idx, len(self.images) - 1))

        # First save immediately when creating a fresh output file (never modifies prelabels).
        if not self.resumed:
            self._save_now(update_status=False)

        self.title(f"Circuit Label Tool — {output_path.name}")
        self.geometry("1420x860")
        self.minsize(1020, 660)

        # Viewer state
        self.pil_img: Image.Image | None = None
        self.tk_img: ImageTk.PhotoImage | None = None
        self.img_w = 1
        self.img_h = 1
        self.zoom = 1.0
        self.selected_ann_id: int | None = None
        self.active_class_id = 0
        self.active_subtype = ""
        self.mode = tk.StringVar(value="select")  # "select" | "draw"
        self.hide_text = tk.BooleanVar(value=False)
        self.done_var = tk.BooleanVar(value=False)
        self.subtype_var = tk.StringVar(value="")
        self.search_var = tk.StringVar(value="")
        self.status_var = tk.StringVar(value="")
        self.progress_var = tk.StringVar(value="")
        self.last_saved_str = "just loaded" if self.resumed else "initialized"

        # Interaction / undo state
        self._drag_kind: str | None = None  # "move" | "resize" | "draw" | "pan"
        self._drag_handle: str = ""
        self._drag_start_img: tuple[float, float] = (0.0, 0.0)
        self._drag_orig_bbox: list[float] | None = None
        self._drag_moved = False
        self._temp_rect_id: int | None = None
        self._undo_stack: list[list[dict[str, Any]]] = []  # snapshots of current image annotations
        self._filtered_class_ids: list[int] = list(range(len(CLASSES)))
        self._updating_class_ui = False

        self._build_ui()
        self._bind_events()
        self._refresh_class_listbox()
        self._refresh_image_combobox()
        self._load_current_image(fit=True)

    # ------------------------------------------------------------------ UI
    def _build_ui(self) -> None:
        # Top toolbar
        top = ttk.Frame(self, padding=(8, 6))
        top.pack(side=tk.TOP, fill=tk.X)

        ttk.Button(top, text="◀ Prev (A)", command=self._prev_image, width=11).pack(side=tk.LEFT, padx=2)
        self.img_combo = ttk.Combobox(top, state="readonly", width=44)
        self.img_combo.pack(side=tk.LEFT, padx=4)
        self.img_combo.bind("<<ComboboxSelected>>", self._on_combo_selected)
        ttk.Button(top, text="Next (D) ▶", command=self._next_image, width=11).pack(side=tk.LEFT, padx=2)
        ttk.Button(top, text="Next Undone", command=self._next_undone, width=12).pack(side=tk.LEFT, padx=(2, 8))

        ttk.Checkbutton(
            top, text="Done (M)", variable=self.done_var, command=self._toggle_done
        ).pack(side=tk.LEFT, padx=(0, 8))
        ttk.Label(top, textvariable=self.progress_var, font=("Segoe UI", 9, "bold")).pack(side=tk.LEFT, padx=(0, 14))

        ttk.Separator(top, orient=tk.VERTICAL).pack(side=tk.LEFT, fill=tk.Y, padx=6)
        ttk.Button(top, text="−", width=3, command=lambda: self._zoom_by(0.8)).pack(side=tk.LEFT, padx=1)
        ttk.Button(top, text="+", width=3, command=lambda: self._zoom_by(1.25)).pack(side=tk.LEFT, padx=1)
        ttk.Button(top, text="Fit (0)", width=7, command=self._fit_image).pack(side=tk.LEFT, padx=2)
        ttk.Checkbutton(
            top, text="Hide text (T)", variable=self.hide_text, command=self._redraw
        ).pack(side=tk.LEFT, padx=8)
        ttk.Button(top, text="Save (Ctrl+S)", command=self._save_now, width=12).pack(side=tk.RIGHT, padx=2)
        ttk.Button(top, text="Undo (Ctrl+Z)", command=self._undo, width=12).pack(side=tk.RIGHT, padx=2)

        # Main split: Canvas (left) + Side panel (right)
        main = ttk.Frame(self)
        main.pack(side=tk.TOP, fill=tk.BOTH, expand=True)

        canvas_frame = ttk.Frame(main)
        canvas_frame.pack(side=tk.LEFT, fill=tk.BOTH, expand=True)
        self.canvas = tk.Canvas(canvas_frame, bg="#262626", highlightthickness=0, cursor="arrow")
        hbar = ttk.Scrollbar(canvas_frame, orient=tk.HORIZONTAL, command=self.canvas.xview)
        vbar = ttk.Scrollbar(canvas_frame, orient=tk.VERTICAL, command=self.canvas.yview)
        self.canvas.configure(xscrollcommand=hbar.set, yscrollcommand=vbar.set)
        hbar.pack(side=tk.BOTTOM, fill=tk.X)
        vbar.pack(side=tk.RIGHT, fill=tk.Y)
        self.canvas.pack(side=tk.LEFT, fill=tk.BOTH, expand=True)

        # Right panel
        side = ttk.Frame(main, width=300, padding=(10, 8))
        side.pack(side=tk.RIGHT, fill=tk.Y)
        side.pack_propagate(False)

        mode_box = ttk.LabelFrame(side, text="Tool Mode", padding=6)
        mode_box.pack(fill=tk.X, pady=(0, 8))
        ttk.Radiobutton(
            mode_box, text="Select / Move / Resize (V)", variable=self.mode, value="select", command=self._update_cursor
        ).pack(anchor=tk.W)
        ttk.Radiobutton(
            mode_box, text="Draw New Box (N)", variable=self.mode, value="draw", command=self._update_cursor
        ).pack(anchor=tk.W)
        ttk.Button(mode_box, text="Delete Selected Box (Del)", command=self._delete_selected).pack(
            fill=tk.X, pady=(6, 0)
        )

        # Searchable 22-class selector
        cls_box = ttk.LabelFrame(side, text="Class (22 — searchable)", padding=6)
        cls_box.pack(fill=tk.BOTH, expand=True, pady=(0, 8))
        self.search_entry = ttk.Entry(cls_box, textvariable=self.search_var)
        self.search_entry.pack(fill=tk.X, pady=(0, 4))
        self.search_var.trace_add("write", lambda *_: self._refresh_class_listbox())
        self.search_entry.bind("<Return>", self._apply_first_search_hit)
        self.search_entry.bind("<Escape>", lambda _e: self.search_var.set(""))

        list_frame = ttk.Frame(cls_box)
        list_frame.pack(fill=tk.BOTH, expand=True)
        cls_scroll = ttk.Scrollbar(list_frame, orient=tk.VERTICAL)
        self.class_list = tk.Listbox(
            list_frame, yscrollcommand=cls_scroll.set, exportselection=False, font=("Consolas", 10)
        )
        cls_scroll.configure(command=self.class_list.yview)
        cls_scroll.pack(side=tk.RIGHT, fill=tk.Y)
        self.class_list.pack(side=tk.LEFT, fill=tk.BOTH, expand=True)
        self.class_list.bind("<<ListboxSelect>>", self._on_class_list_select)

        # Optional subtype selector
        sub_box = ttk.LabelFrame(side, text="Subtype (optional, per box)", padding=6)
        sub_box.pack(fill=tk.X, pady=(0, 8))
        sub_grid = ttk.Frame(sub_box)
        sub_grid.pack(fill=tk.X)
        for i, val in enumerate(SUBTYPE_OPTIONS):
            r, c = divmod(i, 2)
            ttk.Radiobutton(
                sub_grid,
                text=SUBTYPE_LABELS[val],
                variable=self.subtype_var,
                value=val,
                command=self._on_subtype_select,
            ).grid(row=r, column=c, sticky=tk.W, padx=4, pady=1)

        # Shortcut legend
        help_box = ttk.LabelFrame(side, text="Shortcuts", padding=6)
        help_box.pack(fill=tk.X)
        ttk.Label(
            help_box,
            text=(
                "Wheel: zoom  |  Middle/Right-drag: pan\n"
                "Shift+drag: quick draw new box\n"
                "V: select  |  N: draw  |  Del: delete\n"
                "T: hide/show text  |  M: toggle Done\n"
                "A / D: prev / next  |  Ctrl+Z: undo"
            ),
            font=("Segoe UI", 8),
            justify=tk.LEFT,
        ).pack(anchor=tk.W)

        # Status bar
        status_bar = ttk.Label(self, textvariable=self.status_var, relief=tk.SUNKEN, anchor=tk.W, padding=(8, 3))
        status_bar.pack(side=tk.BOTTOM, fill=tk.X)

    def _bind_events(self) -> None:
        self.canvas.bind("<ButtonPress-1>", self._on_left_down)
        self.canvas.bind("<B1-Motion>", self._on_left_drag)
        self.canvas.bind("<ButtonRelease-1>", self._on_left_up)
        self.canvas.bind("<ButtonPress-2>", self._on_pan_down)
        self.canvas.bind("<B2-Motion>", self._on_pan_drag)
        self.canvas.bind("<ButtonPress-3>", self._on_pan_down)
        self.canvas.bind("<B3-Motion>", self._on_pan_drag)
        self.canvas.bind("<MouseWheel>", self._on_wheel)
        self.canvas.bind("<Button-4>", lambda e: self._zoom_by(1.15, e))
        self.canvas.bind("<Button-5>", lambda e: self._zoom_by(0.87, e))
        self.canvas.bind("<Motion>", self._on_mouse_move)

        self.bind("<Control-s>", lambda _e: self._save_now())
        self.bind("<Control-z>", lambda _e: self._undo())
        self.bind("<Delete>", self._key_guard(self._delete_selected))
        self.bind("<BackSpace>", self._key_guard(self._delete_selected))
        self.bind("v", self._key_guard(lambda: self._set_mode("select")))
        self.bind("n", self._key_guard(lambda: self._set_mode("draw")))
        self.bind("t", self._key_guard(self._toggle_hide_text))
        self.bind("m", self._key_guard(self._toggle_done_hotkey))
        self.bind("a", self._key_guard(self._prev_image))
        self.bind("d", self._key_guard(self._next_image))
        self.bind("0", self._key_guard(self._fit_image))
        self.bind("+", self._key_guard(lambda: self._zoom_by(1.25)))
        self.bind("=", self._key_guard(lambda: self._zoom_by(1.25)))
        self.bind("-", self._key_guard(lambda: self._zoom_by(0.8)))
        self.protocol("WM_DELETE_WINDOW", self._on_close)

    def _key_guard(self, fn):
        def handler(_event):
            if self.focus_get() is self.search_entry:
                return
            fn()
        return handler

    # ------------------------------------------------------------ Data helpers
    def _cur_image_info(self) -> dict[str, Any]:
        return self.images[self.cur_idx]

    def _cur_image_id(self) -> int:
        return int(self._cur_image_info()["id"])

    def _cur_anns(self) -> list[dict[str, Any]]:
        iid = self._cur_image_id()
        return [a for a in self.coco["annotations"] if int(a["image_id"]) == iid]

    def _visible_anns(self) -> list[dict[str, Any]]:
        anns = self._cur_anns()
        if self.hide_text.get():
            anns = [a for a in anns if int(a["category_id"]) != TEXT_ID]
        return anns

    def _get_ann(self, ann_id: int | None) -> dict[str, Any] | None:
        if ann_id is None:
            return None
        for a in self.coco["annotations"]:
            if int(a["id"]) == ann_id:
                return a
        return None

    def _push_undo(self) -> None:
        snap = copy.deepcopy(self._cur_anns())
        self._undo_stack.append(snap)
        if len(self._undo_stack) > 40:
            self._undo_stack.pop(0)

    def _undo(self) -> None:
        if not self._undo_stack:
            return
        iid = self._cur_image_id()
        prev = self._undo_stack.pop()
        self.coco["annotations"] = [a for a in self.coco["annotations"] if int(a["image_id"]) != iid] + prev
        if self._get_ann(self.selected_ann_id) is None:
            self.selected_ann_id = None
        self._sync_side_panel_from_selection()
        self._save_now()
        self._redraw()

    def _save_now(self, update_status: bool = True) -> None:
        self.coco.setdefault("info", {})["last_image_index"] = self.cur_idx
        self.coco["info"]["updated_at"] = time.strftime("%Y-%m-%d %H:%M:%S")
        _atomic_write_json(self.output_path, self.coco)
        self.last_saved_str = time.strftime("%H:%M:%S")
        if update_status:
            self._update_status()

    def _on_close(self) -> None:
        self._save_now(update_status=False)
        self.destroy()

    # ------------------------------------------------------------- Navigation
    def _refresh_image_combobox(self) -> None:
        items = []
        done_count = 0
        for i, im in enumerate(self.images):
            mark = "✓" if im.get("done") else " "
            if im.get("done"):
                done_count += 1
            items.append(f"[{mark}] {i + 1:02d}/{len(self.images)} {Path(im['file_name']).name}")
        self.img_combo["values"] = items
        self.img_combo.current(self.cur_idx)
        self.progress_var.set(f"{done_count} / {len(self.images)} done")

    def _load_current_image(self, fit: bool = True) -> None:
        info = self._cur_image_info()
        img_path = self.images_dir / info["file_name"]
        if not img_path.exists():
            img_path = self.images_dir / Path(info["file_name"]).name
        if not img_path.exists():
            messagebox.showerror("Missing image", f"Image not found:\n{img_path}")
            return

        with Image.open(img_path) as raw:
            self.pil_img = ImageOps.exif_transpose(raw).convert("RGB")
        self.img_w, self.img_h = self.pil_img.size
        self.selected_ann_id = None
        self._undo_stack.clear()
        self.done_var.set(bool(info.get("done", False)))
        self._refresh_image_combobox()
        self._sync_side_panel_from_selection()
        if fit:
            self.update_idletasks()
            self._fit_image()
        else:
            self._redraw()
        self._save_now()

    def _on_combo_selected(self, _event=None) -> None:
        idx = self.img_combo.current()
        if 0 <= idx < len(self.images) and idx != self.cur_idx:
            self.cur_idx = idx
            self._load_current_image(fit=True)

    def _prev_image(self) -> None:
        if self.cur_idx > 0:
            self.cur_idx -= 1
            self._load_current_image(fit=True)

    def _next_image(self) -> None:
        if self.cur_idx < len(self.images) - 1:
            self.cur_idx += 1
            self._load_current_image(fit=True)

    def _next_undone(self) -> None:
        n = len(self.images)
        for offset in range(1, n + 1):
            idx = (self.cur_idx + offset) % n
            if not self.images[idx].get("done"):
                self.cur_idx = idx
                self._load_current_image(fit=True)
                return
        messagebox.showinfo("All done", "Every image is marked done!")

    def _toggle_done(self) -> None:
        self._cur_image_info()["done"] = bool(self.done_var.get())
        self._refresh_image_combobox()
        self._save_now()

    def _toggle_done_hotkey(self) -> None:
        self.done_var.set(not self.done_var.get())
        self._toggle_done()

    # --------------------------------------------------------------- Controls
    def _set_mode(self, m: str) -> None:
        self.mode.set(m)
        self._update_cursor()
        self._update_status()

    def _update_cursor(self) -> None:
        self.canvas.configure(cursor="crosshair" if self.mode.get() == "draw" else "arrow")

    def _toggle_hide_text(self) -> None:
        self.hide_text.set(not self.hide_text.get())
        if self.hide_text.get():
            sel = self._get_ann(self.selected_ann_id)
            if sel is not None and int(sel["category_id"]) == TEXT_ID:
                self.selected_ann_id = None
                self._sync_side_panel_from_selection()
        self._redraw()

    def _refresh_class_listbox(self) -> None:
        q = self.search_var.get().strip().lower()
        self._filtered_class_ids = [
            cid for cid, name in enumerate(CLASSES)
            if not q or q in name.lower() or q == str(cid)
        ]
        self.class_list.delete(0, tk.END)
        for cid in self._filtered_class_ids:
            self.class_list.insert(tk.END, f"{cid:2d}: {CLASSES[cid]}")
        # Highlight active class if present
        target_cid = self.active_class_id
        sel = self._get_ann(self.selected_ann_id)
        if sel is not None:
            target_cid = int(sel["category_id"])
        if target_cid in self._filtered_class_ids:
            pos = self._filtered_class_ids.index(target_cid)
            self.class_list.selection_clear(0, tk.END)
            self.class_list.selection_set(pos)
            self.class_list.see(pos)

    def _on_class_list_select(self, _event=None) -> None:
        if self._updating_class_ui:
            return
        idxs = self.class_list.curselection()
        if not idxs:
            return
        cid = self._filtered_class_ids[idxs[0]]
        self._apply_class_id(cid)

    def _apply_first_search_hit(self, _event=None) -> None:
        if self._filtered_class_ids:
            self._apply_class_id(self._filtered_class_ids[0])
            self.canvas.focus_set()

    def _apply_class_id(self, cid: int) -> None:
        self.active_class_id = cid
        ann = self._get_ann(self.selected_ann_id)
        if ann is not None and int(ann["category_id"]) != cid:
            self._push_undo()
            ann["category_id"] = cid
            self._save_now()
            self._redraw()
        self._update_status()

    def _on_subtype_select(self) -> None:
        val = self.subtype_var.get()
        self.active_subtype = val
        ann = self._get_ann(self.selected_ann_id)
        if ann is not None:
            cur_val = str(ann.get("subtype", ""))
            if cur_val != val:
                self._push_undo()
                if val:
                    ann["subtype"] = val
                else:
                    ann.pop("subtype", None)
                self._save_now()
                self._redraw()
        self._update_status()

    def _sync_side_panel_from_selection(self) -> None:
        ann = self._get_ann(self.selected_ann_id)
        self._updating_class_ui = True
        try:
            if ann is not None:
                cid = int(ann["category_id"])
                self.active_class_id = cid
                self.subtype_var.set(str(ann.get("subtype", "")))
                if cid in self._filtered_class_ids:
                    pos = self._filtered_class_ids.index(cid)
                    self.class_list.selection_clear(0, tk.END)
                    self.class_list.selection_set(pos)
                    self.class_list.see(pos)
            else:
                self.subtype_var.set(self.active_subtype)
        finally:
            self._updating_class_ui = False
        self._update_status()

    def _delete_selected(self) -> None:
        if self.selected_ann_id is None:
            return
        self._push_undo()
        tid = self.selected_ann_id
        self.coco["annotations"] = [a for a in self.coco["annotations"] if int(a["id"]) != tid]
        self.selected_ann_id = None
        self._sync_side_panel_from_selection()
        self._save_now()
        self._redraw()

    # ------------------------------------------------------------ Zoom / Coord
    def _fit_image(self) -> None:
        if self.pil_img is None:
            return
        cw = max(200, self.canvas.winfo_width() - 24)
        ch = max(200, self.canvas.winfo_height() - 24)
        fit_z = min(cw / float(self.img_w), ch / float(self.img_h))
        self.zoom = max(0.25, min(fit_z, 5.0))
        self._redraw()

    def _zoom_by(self, factor: float, event=None) -> None:
        if self.pil_img is None:
            return
        old_z = self.zoom
        new_z = max(0.25, min(8.0, old_z * factor))
        if abs(new_z - old_z) < 1e-4:
            return
        self.zoom = new_z
        self._redraw()

    def _on_wheel(self, event) -> None:
        self._zoom_by(1.15 if event.delta > 0 else 0.87, event)

    def _event_to_img(self, event) -> tuple[float, float]:
        cx = self.canvas.canvasx(event.x)
        cy = self.canvas.canvasy(event.y)
        return cx / self.zoom, cy / self.zoom

    def _handles_for(self, bbox: list[float]) -> dict[str, tuple[float, float]]:
        x, y, w, h = bbox
        x1, y1, x2, y2 = x * self.zoom, y * self.zoom, (x + w) * self.zoom, (y + h) * self.zoom
        mx, my = (x1 + x2) * 0.5, (y1 + y2) * 0.5
        return {
            "nw": (x1, y1),
            "n": (mx, y1),
            "ne": (x2, y1),
            "e": (x2, my),
            "se": (x2, y2),
            "s": (mx, y2),
            "sw": (x1, y2),
            "w": (x1, my),
        }

    def _hit_handle(self, cx: float, cy: float, ann: dict[str, Any]) -> str:
        for name, (hx, hy) in self._handles_for(ann["bbox"]).items():
            if abs(cx - hx) <= HANDLE_HIT and abs(cy - hy) <= HANDLE_HIT:
                return name
        return ""

    def _hit_box(self, ix: float, iy: float) -> dict[str, Any] | None:
        # Prefer smallest box containing point so nested symbols/dots are easy to click.
        hits = []
        for a in self._visible_anns():
            x, y, w, h = a["bbox"]
            if x <= ix <= x + w and y <= iy <= y + h:
                hits.append((w * h, a))
        if not hits:
            return None
        hits.sort(key=lambda t: t[0])
        return hits[0][1]

    # ------------------------------------------------------------ Mouse events
    def _on_pan_down(self, event) -> None:
        self.canvas.scan_mark(event.x, event.y)

    def _on_pan_drag(self, event) -> None:
        self.canvas.scan_dragto(event.x, event.y, gain=1)

    def _on_mouse_move(self, event) -> None:
        if self.mode.get() == "draw":
            self.canvas.configure(cursor="crosshair")
            return
        sel = self._get_ann(self.selected_ann_id)
        if sel is not None:
            h = self._hit_handle(self.canvas.canvasx(event.x), self.canvas.canvasy(event.y), sel)
            cmap = {
                "nw": "top_left_corner", "se": "bottom_right_corner",
                "ne": "top_right_corner", "sw": "bottom_left_corner",
                "n": "top_side", "s": "bottom_side",
                "e": "right_side", "w": "left_side",
            }
            if h:
                self.canvas.configure(cursor=cmap[h])
                return
        self.canvas.configure(cursor="arrow")

    def _on_left_down(self, event) -> None:
        self.canvas.focus_set()
        cx, cy = self.canvas.canvasx(event.x), self.canvas.canvasy(event.y)
        ix, iy = cx / self.zoom, cy / self.zoom
        shift_held = bool(event.state & 0x0001)

        if self.mode.get() == "draw" or shift_held:
            self._drag_kind = "draw"
            self._drag_start_img = (max(0.0, min(ix, self.img_w)), max(0.0, min(iy, self.img_h)))
            self._drag_moved = False
            return

        # Check resize handles of currently selected box first.
        sel = self._get_ann(self.selected_ann_id)
        if sel is not None:
            h = self._hit_handle(cx, cy, sel)
            if h:
                self._drag_kind = "resize"
                self._drag_handle = h
                self._drag_start_img = (ix, iy)
                self._drag_orig_bbox = list(sel["bbox"])
                self._drag_moved = False
                return

        hit = self._hit_box(ix, iy)
        if hit is not None:
            self.selected_ann_id = int(hit["id"])
            self._sync_side_panel_from_selection()
            self._drag_kind = "move"
            self._drag_start_img = (ix, iy)
            self._drag_orig_bbox = list(hit["bbox"])
            self._drag_moved = False
            self._redraw()
        else:
            self.selected_ann_id = None
            self._sync_side_panel_from_selection()
            self._drag_kind = None
            self._redraw()

    def _on_left_drag(self, event) -> None:
        if self._drag_kind is None:
            return
        ix, iy = self._event_to_img(event)
        ix = max(0.0, min(ix, float(self.img_w)))
        iy = max(0.0, min(iy, float(self.img_h)))

        if self._drag_kind == "draw":
            self._drag_moved = True
            sx, sy = self._drag_start_img
            if self._temp_rect_id is not None:
                self.canvas.delete(self._temp_rect_id)
            col = _color_hex(CLASSES[self.active_class_id])
            self._temp_rect_id = self.canvas.create_rectangle(
                sx * self.zoom, sy * self.zoom, ix * self.zoom, iy * self.zoom,
                outline=col, width=2, dash=(5, 3),
            )
            return

        sel = self._get_ann(self.selected_ann_id)
        if sel is None or self._drag_orig_bbox is None:
            return

        if not self._drag_moved:
            self._push_undo()
            self._drag_moved = True

        ox, oy, ow, oh = self._drag_orig_bbox
        dx, dy = ix - self._drag_start_img[0], iy - self._drag_start_img[1]
        if self._drag_kind == "move":
            nx = max(0.0, min(ox + dx, self.img_w - ow))
            ny = max(0.0, min(oy + dy, self.img_h - oh))
            sel["bbox"] = [round(nx, 2), round(ny, 2), round(ow, 2), round(oh, 2)]
        elif self._drag_kind == "resize":
            x1, y1, x2, y2 = ox, oy, ox + ow, oy + oh
            h = self._drag_handle
            if "w" in h:
                x1 = max(0.0, min(ix, x2 - MIN_BOX_PX))
            if "e" in h:
                x2 = min(float(self.img_w), max(ix, x1 + MIN_BOX_PX))
            if "n" in h:
                y1 = max(0.0, min(iy, y2 - MIN_BOX_PX))
            if "s" in h:
                y2 = min(float(self.img_h), max(iy, y1 + MIN_BOX_PX))
            sel["bbox"] = [round(x1, 2), round(y1, 2), round(x2 - x1, 2), round(y2 - y1, 2)]
            sel["area"] = round((x2 - x1) * (y2 - y1), 2)
        self._redraw()

    def _on_left_up(self, event) -> None:
        if self._drag_kind == "draw":
            if self._temp_rect_id is not None:
                self.canvas.delete(self._temp_rect_id)
                self._temp_rect_id = None
            if self._drag_moved:
                ix, iy = self._event_to_img(event)
                ix = max(0.0, min(ix, float(self.img_w)))
                iy = max(0.0, min(iy, float(self.img_h)))
                sx, sy = self._drag_start_img
                x1, x2 = min(sx, ix), max(sx, ix)
                y1, y2 = min(sy, iy), max(sy, iy)
                if (x2 - x1) >= MIN_BOX_PX and (y2 - y1) >= MIN_BOX_PX:
                    self._push_undo()
                    new_ann: dict[str, Any] = {
                        "id": self.next_ann_id,
                        "image_id": self._cur_image_id(),
                        "category_id": self.active_class_id,
                        "bbox": [round(x1, 2), round(y1, 2), round(x2 - x1, 2), round(y2 - y1, 2)],
                        "area": round((x2 - x1) * (y2 - y1), 2),
                        "iscrowd": 0,
                    }
                    if self.active_subtype:
                        new_ann["subtype"] = self.active_subtype
                    self.next_ann_id += 1
                    self.coco["annotations"].append(new_ann)
                    self.selected_ann_id = int(new_ann["id"])
                    self._sync_side_panel_from_selection()
                    self._save_now()
                    self._redraw()
        elif self._drag_kind in ("move", "resize") and self._drag_moved:
            self._save_now()
        self._drag_kind = None
        self._drag_orig_bbox = None
        self._drag_moved = False

    # --------------------------------------------------------------- Drawing
    def _redraw(self) -> None:
        if self.pil_img is None:
            return
        self.canvas.delete("all")
        dw = max(1, int(round(self.img_w * self.zoom)))
        dh = max(1, int(round(self.img_h * self.zoom)))
        interp = Image.Resampling.NEAREST if self.zoom >= 2.0 else Image.Resampling.BILINEAR
        resized = self.pil_img.resize((dw, dh), interp)
        self.tk_img = ImageTk.PhotoImage(resized)
        self.canvas.create_image(0, 0, anchor=tk.NW, image=self.tk_img)
        self.canvas.configure(scrollregion=(0, 0, dw, dh))

        # Draw unselected first, selected on top
        vis = self._visible_anns()
        sel_id = self.selected_ann_id
        ordered = sorted(vis, key=lambda a: 1 if int(a["id"]) == sel_id else 0)
        for ann in ordered:
            x, y, w, h = ann["bbox"]
            cid = int(ann["category_id"])
            cname = CLASSES[cid]
            is_sel = int(ann["id"]) == sel_id
            col = _color_hex(cname)
            x1, y1, x2, y2 = x * self.zoom, y * self.zoom, (x + w) * self.zoom, (y + h) * self.zoom

            if is_sel:
                self.canvas.create_rectangle(x1, y1, x2, y2, outline="#FFFFFF", width=4)
                self.canvas.create_rectangle(x1, y1, x2, y2, outline=col, width=2, dash=(6, 3))
            else:
                self.canvas.create_rectangle(x1, y1, x2, y2, outline=col, width=2)

            sub = ann.get("subtype", "")
            txt = f"{cname} [{sub}]" if sub else cname
            ly = y1 - 14 if y1 >= 15 else y1 + 1
            bg_id = self.canvas.create_rectangle(x1, ly, x1 + max(24, len(txt) * 6 + 6), ly + 14, fill=col, outline="")
            txt_id = self.canvas.create_text(
                x1 + 3, ly + 7, text=txt, anchor=tk.W, fill="#FFFFFF", font=("Segoe UI", 8, "bold" if is_sel else "normal")
            )
            tb = self.canvas.bbox(txt_id)
            if tb:
                self.canvas.coords(bg_id, tb[0] - 2, tb[1] - 1, tb[2] + 2, tb[3] + 1)

            if is_sel:
                for _hn, (hx, hy) in self._handles_for(ann["bbox"]).items():
                    self.canvas.create_rectangle(
                        hx - HANDLE_RADIUS, hy - HANDLE_RADIUS,
                        hx + HANDLE_RADIUS, hy + HANDLE_RADIUS,
                        fill="#FFFFFF", outline="#111111", width=1.5,
                    )
        self._update_status()

    def _update_status(self) -> None:
        info = self._cur_image_info()
        anns = self._cur_anns()
        non_text = sum(1 for a in anns if int(a["category_id"]) != TEXT_ID)
        sel = self._get_ann(self.selected_ann_id)
        sel_str = "none"
        if sel is not None:
            sub = f" [{sel['subtype']}]" if sel.get("subtype") else ""
            sel_str = f"{CLASSES[int(sel['category_id'])]}{sub} {sel['bbox']}"
        self.status_var.set(
            f"{Path(info['file_name']).name} ({self.img_w}x{self.img_h}) | zoom={self.zoom*100:.0f}% | "
            f"mode={self.mode.get()} | boxes={len(anns)} ({non_text} non-text) | sel={sel_str} | "
            f"autosaved={self.last_saved_str} → {self.output_path.name}"
        )


def main() -> None:
    parser = argparse.ArgumentParser(description="Local Tkinter COCO bounding-box labeling tool.")
    parser.add_argument(
        "--images-dir",
        type=Path,
        default=DETECTOR_ROOT / "real_test_photos",
        help="Directory containing the images referenced in the COCO JSON.",
    )
    parser.add_argument(
        "--prelabels",
        type=Path,
        default=DETECTOR_ROOT / "real_test_photos" / "prelabels_v1_nms_coco.json",
        help="Read-only COCO pre-labels JSON (never overwritten).",
    )
    parser.add_argument(
        "--output",
        type=Path,
        default=DETECTOR_ROOT / "real_test_photos" / "gt_dev27_coco.json",
        help="Corrected GT output COCO JSON (resumes if it already exists).",
    )
    args = parser.parse_args()

    app = CircuitLabelTool(args.images_dir, args.prelabels, args.output)
    app.mainloop()


if __name__ == "__main__":
    main()
