// ---------------- Export ----------------
// TIFF und PNG werden streifenweise direkt in die Datei geschrieben (mit dpi-Angabe),
// das fertige Bild muss also nie komplett im Speicher liegen.

String F(float v) { return String.format(Locale.US, "%.3f", v); }

String newDir() {
  return "export/mancos_" + nf(year(), 4) + nf(month(), 2) + nf(day(), 2) + "_"
    + nf(hour(), 2) + nf(minute(), 2) + nf(second(), 2) + "_s" + pSeed.i();
}

String exportBase(String d) {
  new File(sketchPath(d)).mkdirs();
  return sketchPath(d) + File.separator + MODE_FILE[pMode.i()] + "_" + FORMAT_NAMES[pFormat.i()] + "_" + pDpi.i() + "dpi";
}

// ---- TIFF: unkomprimiert, RGB 8 bit, ein Strip, Auflösung in dpi ----
void exportTiff(String d) {
  final int W = exportW(), H = exportH(), dpi = pDpi.i();
  long bytes = (long) W * H * 3;
  if (bytes > Integer.MAX_VALUE) { flash("TIFF zu groß (> 2 GB), dpi senken"); return; }
  String path = exportBase(d) + ".tif";
  println("TIFF " + W + " x " + H + " -> " + path);
  try {
    final DataOutputStream out = new DataOutputStream(new BufferedOutputStream(new FileOutputStream(path), 1 << 20));
    final int entries = 13;
    final int ifdEnd = 8 + 2 + entries * 12 + 4;
    final int bpsOff = ifdEnd, xresOff = bpsOff + 6, yresOff = xresOff + 8, dataOff = yresOff + 8;

    out.writeBytes("MM");
    out.writeShort(42);
    out.writeInt(8);
    out.writeShort(entries);
    tiffEntry(out, 256, 4, 1, W);                // ImageWidth
    tiffEntry(out, 257, 4, 1, H);                // ImageLength
    tiffEntry(out, 258, 3, 3, bpsOff);           // BitsPerSample -> 8,8,8
    tiffShort(out, 259, 1);                      // Compression: keine
    tiffShort(out, 262, 2);                      // Photometric: RGB
    tiffEntry(out, 273, 4, 1, dataOff);          // StripOffsets
    tiffShort(out, 277, 3);                      // SamplesPerPixel
    tiffEntry(out, 278, 4, 1, H);                // RowsPerStrip
    tiffEntry(out, 279, 4, 1, (int) bytes);      // StripByteCounts
    tiffEntry(out, 282, 5, 1, xresOff);          // XResolution
    tiffEntry(out, 283, 5, 1, yresOff);          // YResolution
    tiffShort(out, 284, 1);                      // PlanarConfiguration: interleaved
    tiffShort(out, 296, 2);                      // ResolutionUnit: Zoll
    out.writeInt(0);                             // kein weiteres IFD
    out.writeShort(8); out.writeShort(8); out.writeShort(8);
    out.writeInt(dpi); out.writeInt(1);
    out.writeInt(dpi); out.writeInt(1);

    renderBands(W, H, new RowSink() {
      byte[] buf;
      public void put(int y0, int rows, int w, int[] rgb) {
        int n = rows * w;
        if (buf == null || buf.length < n * 3) buf = new byte[n * 3];
        for (int i = 0; i < n; i++) {
          int c = rgb[i];
          buf[3 * i] = (byte) (c >> 16);
          buf[3 * i + 1] = (byte) (c >> 8);
          buf[3 * i + 2] = (byte) c;
        }
        try { out.write(buf, 0, n * 3); } catch (IOException e) { throw new RuntimeException(e); }
      }
    }, true);
    out.close();
  } catch (Exception e) {
    flash("TIFF-Fehler: " + e.getMessage());
    e.printStackTrace();
  }
}

void tiffEntry(DataOutputStream out, int tag, int type, int count, int value) throws IOException {
  out.writeShort(tag); out.writeShort(type); out.writeInt(count); out.writeInt(value);
}

void tiffShort(DataOutputStream out, int tag, int value) throws IOException {
  out.writeShort(tag); out.writeShort(3); out.writeInt(1); out.writeShort(value); out.writeShort(0);
}

// ---- PNG: RGB 8 bit, Sub-Filter, Deflate, pHYs mit dpi ----
void exportPng(String d) {
  final int W = exportW(), H = exportH();
  String path = exportBase(d) + ".png";
  println("PNG " + W + " x " + H + " -> " + path);
  try {
    final PngStream png = new PngStream(path, W, H, pDpi.i());
    renderBands(W, H, new RowSink() {
      public void put(int y0, int rows, int w, int[] rgb) {
        try { for (int r = 0; r < rows; r++) png.row(rgb, r * w); } catch (IOException e) { throw new RuntimeException(e); }
      }
    }, true);
    png.close();
  } catch (Exception e) {
    flash("PNG-Fehler: " + e.getMessage());
    e.printStackTrace();
  }
}

class PngStream {
  DataOutputStream out;
  ByteArrayOutputStream buf = new ByteArrayOutputStream(1 << 20);
  DeflaterOutputStream dos;
  int w;
  byte[] line;

  PngStream(String path, int w, int h, int dpi) throws IOException {
    this.w = w;
    line = new byte[1 + w * 3];
    out = new DataOutputStream(new BufferedOutputStream(new FileOutputStream(path), 1 << 20));
    out.write(new byte[] { (byte) 137, 80, 78, 71, 13, 10, 26, 10 });
    ByteArrayOutputStream ih = new ByteArrayOutputStream();
    DataOutputStream d = new DataOutputStream(ih);
    d.writeInt(w); d.writeInt(h);
    d.writeByte(8); d.writeByte(2); d.writeByte(0); d.writeByte(0); d.writeByte(0);
    chunk("IHDR", ih.toByteArray());
    ByteArrayOutputStream ph = new ByteArrayOutputStream();
    DataOutputStream p = new DataOutputStream(ph);
    int ppm = round(dpi / 0.0254);
    p.writeInt(ppm); p.writeInt(ppm); p.writeByte(1);
    chunk("pHYs", ph.toByteArray());
    dos = new DeflaterOutputStream(buf, new Deflater(6), 1 << 16);
  }

  void row(int[] rgb, int off) throws IOException {
    line[0] = 1;  // Sub-Filter
    int pr = 0, pg2 = 0, pb = 0;
    for (int x = 0; x < w; x++) {
      int c = rgb[off + x];
      int r = (c >> 16) & 0xFF, g2 = (c >> 8) & 0xFF, b = c & 0xFF;
      line[1 + 3 * x]     = (byte) (r - pr);
      line[1 + 3 * x + 1] = (byte) (g2 - pg2);
      line[1 + 3 * x + 2] = (byte) (b - pb);
      pr = r; pg2 = g2; pb = b;
    }
    dos.write(line);
    if (buf.size() > (1 << 20)) flushData();
  }

  void flushData() throws IOException {
    if (buf.size() == 0) return;
    chunk("IDAT", buf.toByteArray());
    buf.reset();
  }

  void chunk(String type, byte[] data) throws IOException {
    byte[] t = type.getBytes("US-ASCII");
    CRC32 crc = new CRC32();
    crc.update(t);
    crc.update(data);
    out.writeInt(data.length);
    out.write(t);
    out.write(data);
    out.writeInt((int) crc.getValue());
  }

  void close() throws IOException {
    dos.finish();
    flushData();
    chunk("IEND", new byte[0]);
    out.close();
  }
}

// ---- SVG: alle Lagen gefüllt als Ebenen (Inkscape/Affinity), Maße in mm ----
String hexColor(int c) { return String.format("#%06X", c & 0xFFFFFF); }

String pathData(ArrayList<Loop> loops) {
  StringBuilder sb = new StringBuilder();
  for (Loop l : loops) {
    sb.append('M').append(F(l.x[0])).append(' ').append(F(l.y[0]));
    for (int i = 1; i < l.x.length; i++) sb.append(" L").append(F(l.x[i])).append(' ').append(F(l.y[i]));
    sb.append(" Z ");
  }
  return sb.toString().trim();
}

void exportSvg(String d) {
  boolean lineMode = pMode.i() == 1;
  boolean lay = !lineMode || pGround.i() == 1;
  ensureMaps();
  if (lineMode) ensureLines();
  if (lay) ensureContours();
  PrintWriter w = createWriter(d + "/" + (lineMode ? "linien" : "papercut") + "_" + FORMAT_NAMES[pFormat.i()] + ".svg");
  w.println("<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"no\"?>");
  w.println("<svg xmlns=\"http://www.w3.org/2000/svg\" xmlns:inkscape=\"http://www.inkscape.org/namespaces/inkscape\""
    + " width=\"" + F(sheetW) + "mm\" height=\"" + F(sheetH) + "mm\""
    + " viewBox=\"0 0 " + F(sheetW) + " " + F(sheetH) + "\">");
  if (!lay) w.println("  <rect width=\"" + F(sheetW) + "\" height=\"" + F(sheetH) + "\" fill=\"" + hexColor(PAPER) + "\"/>");
  for (int k = 0; lay && k < layers.size(); k++) {
    ArrayList<Loop> loops = layers.get(k);
    String nm = k == pLayers.i() + 1 ? "Passepartout" : "Lage " + nf(k, 2);
    w.println("  <g id=\"layer_" + nf(k, 2) + "\" inkscape:label=\"" + nm + "\" inkscape:groupmode=\"layer\">");
    if (!loops.isEmpty()) {
      w.println("    <path d=\"" + pathData(loops) + "\" fill=\"" + hexColor(layerCols[k]) + "\" fill-rule=\"evenodd\" stroke=\"none\"/>");
    }
    w.println("  </g>");
  }
  if (lineMode) {
    for (int g = 0; g < 2; g++) {
      w.println("  <g id=\"" + (g == 0 ? "rillen" : "kerben") + "\" inkscape:label=\"" + (g == 0 ? "Rillen" : "Talkerben")
        + "\" inkscape:groupmode=\"layer\" fill=\"" + hexColor(PALS[pPal.i()][0]) + "\" stroke=\"none\">");
      for (Stroke q : strokes) {
        if (q.valley != (g == 1)) continue;
        float[][] o = q.outline();
        StringBuilder sb = new StringBuilder("    <path d=\"");
        for (int i = 0; i < o[0].length; i++) sb.append(i == 0 ? "M" : " L").append(F(o[0][i])).append(' ').append(F(o[1][i]));
        w.println(sb.append(" Z\"/>").toString());
      }
      w.println("  </g>");
    }
  }
  w.flush();
  w.println("</svg>");
  w.flush();
  w.close();
}

// ---- Höhenkarte (Rasterauflösung, 8 bit Graustufen) ----
void exportHeight(String d) {
  new File(sketchPath(d)).mkdirs();
  float mn = Float.MAX_VALUE, mx = -Float.MAX_VALUE;
  for (float v : h) { mn = min(mn, v); mx = max(mx, v); }
  float range = max(0.000001, mx - mn);
  PImage img = createImage(gw, gh, RGB);
  img.loadPixels();
  for (int i = 0; i < h.length; i++) {
    int g2 = constrain(round((h[i] - mn) / range * 255), 0, 255);
    img.pixels[i] = 0xFF000000 | (g2 << 16) | (g2 << 8) | g2;
  }
  img.updatePixels();
  img.save(sketchPath(d + "/heightmap.png"));
}

void writeParams(String d) {
  PrintWriter w = createWriter(d + "/params.txt");
  w.println("# MancosShale Parameter");
  w.println("Blatt (mm) = " + F(sheetW) + " x " + F(sheetH));
  w.println("Export (px) = " + exportW() + " x " + exportH());
  w.println("Raster = " + gw + " x " + gh);
  for (Param p : params) w.println(p.name + " = " + p.show());
  w.flush();
  w.close();
}

void exportAll() {
  String d = newDir();
  exportTiff(d);
  if (pMode.i() > 0) exportSvg(d);
  exportHeight(d);
  writeParams(d);
  flash("Exportiert: " + d);
}
