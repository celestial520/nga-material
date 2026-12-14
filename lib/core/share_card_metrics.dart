/// 长图导出安全 `pixelRatio`。
///
/// `RenderRepaintBoundary.toImage` 的位图受 GPU 最大纹理尺寸（常见 8192/16384）
/// 与显存限制约束，多楼长图若仍用 3.0 倍导出，宽高会轻松突破上限导致黑图或 OOM。
/// 这里按逻辑高度分档：短图保持 3.0 的清晰度，中长图降到 2.0，
/// 超长图压到「总高不超过 8000 逻辑像素」对应的比例，并限制在 1.0～2.0 之间。
double shareCardPixelRatio(double height) {
  if (height <= 2400) return 3.0;
  if (height <= 4500) return 2.0;
  return (8000 / height).clamp(1.0, 2.0).toDouble();
}
