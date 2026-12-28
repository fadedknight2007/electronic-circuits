class SingularMatrixException implements Exception {
  const SingularMatrixException(this.pivotColumn, this.remainingRows);

  final int pivotColumn;
  final List<int> remainingRows;
}

/// Solves `matrix * x = rhs` by Gaussian elimination with scaled partial
/// pivoting. Returns the solution vector, or throws
/// [SingularMatrixException] if the relative pivot falls below [threshold].
List<double> solveLinearSystem(
  List<List<double>> matrix,
  List<double> rhs, {
  double threshold = 1e-12,
}) {
  final n = matrix.length;
  if (rhs.length != n) {
    throw ArgumentError('Matrix and RHS dimensions must match.');
  }
  if (n == 0) {
    return <double>[];
  }

  final a = List<List<double>>.generate(
    n,
    (i) => List<double>.from(matrix[i]),
  );
  final b = List<double>.from(rhs);
  final rowOrder = List<int>.generate(n, (i) => i);
  final rowScale = List<double>.generate(n, (i) {
    var maxAbs = 0.0;
    for (final value in a[i]) {
      final absValue = value.abs();
      if (absValue > maxAbs) {
        maxAbs = absValue;
      }
    }
    return maxAbs;
  });

  for (var k = 0; k < n; k++) {
    var pivotRow = k;
    var bestRatio = 0.0;
    for (var r = k; r < n; r++) {
      final scale = rowScale[r];
      if (scale == 0.0) {
        continue;
      }
      final ratio = a[r][k].abs() / scale;
      if (ratio > bestRatio) {
        bestRatio = ratio;
        pivotRow = r;
      }
    }

    if (bestRatio < threshold) {
      throw SingularMatrixException(k, rowOrder.sublist(k));
    }

    if (pivotRow != k) {
      final tmpRow = a[k];
      a[k] = a[pivotRow];
      a[pivotRow] = tmpRow;

      final tmpB = b[k];
      b[k] = b[pivotRow];
      b[pivotRow] = tmpB;

      final tmpScale = rowScale[k];
      rowScale[k] = rowScale[pivotRow];
      rowScale[pivotRow] = tmpScale;

      final tmpOrder = rowOrder[k];
      rowOrder[k] = rowOrder[pivotRow];
      rowOrder[pivotRow] = tmpOrder;
    }

    final pivot = a[k][k];
    for (var r = k + 1; r < n; r++) {
      final factor = a[r][k] / pivot;
      if (factor == 0.0) {
        continue;
      }
      a[r][k] = 0.0;
      for (var c = k + 1; c < n; c++) {
        a[r][c] -= factor * a[k][c];
      }
      b[r] -= factor * b[k];
    }
  }

  final x = List<double>.filled(n, 0.0);
  for (var i = n - 1; i >= 0; i--) {
    var sum = b[i];
    final row = a[i];
    for (var j = i + 1; j < n; j++) {
      sum -= row[j] * x[j];
    }
    final value = sum / row[i];
    if (!value.isFinite) {
      throw SingularMatrixException(i, <int>[rowOrder[i]]);
    }
    x[i] = value == 0.0 ? 0.0 : value;
  }

  return x;
}
