{{flutter_js}}
{{flutter_build_config}}

// DreamPOS web start (docs/WEB.md):
// - no service worker: the site is revalidated by HTTP caching headers
//   (firebase/hosting_web.json), so a deploy is picked up on reload;
// - CanvasKit from this site (built with --no-web-resources-cdn);
// - fallback fonts from this site only (an empty folder: a glyph missing in
//   the bundled fonts shows as a box instead of a request to Google Fonts).
_flutter.loader.load({
  config: {
    canvasKitBaseUrl: 'canvaskit/',
    fontFallbackBaseUrl: 'assets/fallback-fonts/',
  },
  onEntrypointLoaded: async function (engineInitializer) {
    const appRunner = await engineInitializer.initializeEngine({
      canvasKitBaseUrl: 'canvaskit/',
      fontFallbackBaseUrl: 'assets/fallback-fonts/',
    });
    await appRunner.runApp();
    const splash = document.getElementById('dd-splash');
    if (splash) splash.remove();
  },
});
