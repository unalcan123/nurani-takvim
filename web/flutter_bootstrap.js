{{flutter_js}}
{{flutter_build_config}}

// Samsung TV (Tizen) app opens the site with ?tv=1. The TV browser has no
// usable WebGL (context is lost / GL_OUT_OF_MEMORY), which leaves CanvasKit
// with a black screen, so there CanvasKit draws on the CPU instead.
const tvMode = new URLSearchParams(window.location.search).get('tv') === '1';
if (tvMode) {
  // The browser's ImageDecoder hands images to CanvasKit as GPU textures,
  // which can't be drawn without WebGL (photos stay blank). Hide it so
  // CanvasKit decodes images itself, on the CPU.
  try { window.ImageDecoder = undefined; } catch (e) {}
}
_flutter.loader.load({
  config: tvMode ? { canvasKitForceCpuOnly: true } : {},
});
