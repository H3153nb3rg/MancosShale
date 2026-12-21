// ---------------- Eigenes Rauschen, Zufall, Hilfen ----------------
// Bewusst nicht noise()/random() von Processing: so ist das Ergebnis für einen Seed
// auf jedem Rechner gleich, unabhängig vom Raster, und in mehreren Threads nutzbar.

int hash2(int x, int y, int s) {
  int n = x * 374761393 + y * 668265263 + s * 1274126177;
  n = (n ^ (n >>> 13)) * 1274126177;
  n = (n ^ (n >>> 15)) * 1911520717;
  return n ^ (n >>> 16);
}

float hash01(int x, int y, int s) { return (hash2(x, y, s) >>> 8) / 16777216.0; }

float gradDot(int ix, int iy, float fx, float fy, int s) {
  switch (hash2(ix, iy, s) & 7) {
    case 0: return fx + fy;
    case 1: return fx - fy;
    case 2: return -fx + fy;
    case 3: return -fx - fy;
    case 4: return 1.4142 * fx;
    case 5: return -1.4142 * fx;
    case 6: return 1.4142 * fy;
    default: return -1.4142 * fy;
  }
}

// Gradientenrauschen, etwa -1..1
float gnoise(float x, float y, int s) {
  int ix = floor(x), iy = floor(y);
  float fx = x - ix, fy = y - iy;
  float u = fx * fx * fx * (fx * (fx * 6 - 15) + 10);
  float v = fy * fy * fy * (fy * (fy * 6 - 15) + 10);
  float a = gradDot(ix, iy, fx, fy, s), b = gradDot(ix + 1, iy, fx - 1, fy, s);
  float c = gradDot(ix, iy + 1, fx, fy - 1, s), d = gradDot(ix + 1, iy + 1, fx - 1, fy - 1, s);
  float t = a + (b - a) * u;
  return t + (c + (d - c) * u - t) * v;
}

float fbm(float x, float y, int oct, int s) {
  float sum = 0, amp = 0.5;
  for (int o = 0; o < oct; o++) {
    sum += amp * gnoise(x, y, s + 101 * o);
    x = x * 2.03 + 17.1; y = y * 2.03 + 5.7;
    amp *= 0.5;
  }
  return sum;
}

float smooth01(float e0, float e1, float x) {
  float t = constrain((x - e0) / (e1 - e0), 0, 1);
  return t * t * (3 - 2 * t);
}

// Bilinear im Raster gw x gh, Koordinaten in Zellen
float bilin(float[] a, float x, float y) {
  x = constrain(x, 0, gw - 1.001); y = constrain(y, 0, gh - 1.001);
  int i = (int) x, j = (int) y, k = j * gw + i;
  float u = x - i, v = y - j;
  float p = a[k] + (a[k + 1] - a[k]) * u;
  float q = a[k + gw] + (a[k + gw + 1] - a[k + gw]) * u;
  return p + (q - p) * v;
}

// ---- Zeilen auf alle Kerne verteilen ----
interface RowJob { void row(int y); }

void parallelRows(final int n, final RowJob job) {
  int nt = max(1, Runtime.getRuntime().availableProcessors());
  final AtomicInteger next = new AtomicInteger(0);
  Thread[] ts = new Thread[nt];
  final Throwable[] err = new Throwable[1];
  for (int t = 0; t < nt; t++) {
    ts[t] = new Thread() {
      public void run() {
        try {
          int y;
          while ((y = next.getAndIncrement()) < n) job.row(y);
        } catch (Throwable e) { err[0] = e; }
      }
    };
    ts[t].start();
  }
  for (int t = 0; t < nt; t++) {
    try { ts[t].join(); } catch (InterruptedException e) { }
  }
  if (err[0] != null) throw new RuntimeException(err[0]);
}

// ---- Weichzeichnen (3 x Box ~ Gauß) ----
void boxBlur3(float[] a, float[] t, int w, int hh, int r) {
  for (int p = 0; p < 3; p++) {
    blurH(a, t, w, hh, r);
    blurV(t, a, w, hh, r);
  }
}

void blurH(final float[] src, final float[] dst, final int w, int hh, final int r) {
  final float inv = 1.0 / (2 * r + 1);
  parallelRows(hh, new RowJob() { public void row(int y) {
    int row = y * w;
    float acc = 0;
    for (int k = -r; k <= r; k++) acc += src[row + constrain(k, 0, w - 1)];
    for (int x = 0; x < w; x++) {
      dst[row + x] = acc * inv;
      acc += src[row + min(w - 1, x + r + 1)] - src[row + max(0, x - r)];
    }
  } });
}

void blurV(final float[] src, final float[] dst, final int w, final int hh, final int r) {
  final float inv = 1.0 / (2 * r + 1);
  final int BL = 64;                       // Spaltenblöcke, schont den Cache
  parallelRows((w + BL - 1) / BL, new RowJob() { public void row(int b) {
    int x0 = b * BL, x1 = min(w, x0 + BL), n = x1 - x0;
    float[] acc = new float[n];
    for (int k = -r; k <= r; k++) {
      int o = constrain(k, 0, hh - 1) * w + x0;
      for (int i = 0; i < n; i++) acc[i] += src[o + i];
    }
    for (int y = 0; y < hh; y++) {
      int o = y * w + x0, p = min(hh - 1, y + r + 1) * w + x0, q = max(0, y - r) * w + x0;
      for (int i = 0; i < n; i++) {
        dst[o + i] = acc[i] * inv;
        acc[i] += src[p + i] - src[q + i];
      }
    }
  } });
}
