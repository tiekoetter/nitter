import std/[os, parsecfg, strutils, tables, unittest, uri]
import jester, markdown
import config, formatters, prefs, types, utils
import views/general

var cfg = types.Config(title: "Nitter test", hostname: "localhost", enableSearch: false)

when declared(themeFavicon):
  import routes/[router_utils, search]
  import views/[search, feature]
  import query, api, apiutils, redis_cache, multiuser

  router linkOnlySearch:
    extend search, ""

proc requestFor(path: string): jester.Request =
  initRequest(NativeRequest(url: parseUri(path), reqMethod: HttpGet,
                            headers: newHttpHeaders()), newSettings())

suite "Fork customizations":
  test "Markdown rendering and HTML stripping work together":
    check stripHtml(markdown("**hello**")).strip == "hello"

  test "navbar does not include Liberapay":
    let html = renderMain(renderError("test"), requestFor("/about"), cfg)
    check "liberapay.com" notin html

  when declared(parseTwitterLink):
    test "browser favicon follows the selected theme":
      for (theme, color) in {
        "Nitter": "#ff6c60",
        "Black": "#ff6c60",
        "Dracula": "#bd93f9",
        "Mastodon": "#9BAEC8",
        "Pleroma": "#D8A070",
        "Twitter": "#1DA1F2",
        "Twitter Dark": "#1B95E0",
        "Unknown": "#ff6c60"}:
        var preferences = defaultPrefs
        preferences.theme = theme
        let html = renderMain(renderError("test"), requestFor("/"), cfg, preferences)
        let prefix = "data:image/svg+xml,"
        let start = html.find(prefix)
        require start >= 0
        let finish = html.find('"', start)
        require finish > start
        let svg = decodeUrl(html[start + prefix.len ..< finish], decodePlus=false)
        check "fill=\"" & color & "\"" in svg
        check "<svg" in svg
        if theme == "Dracula":
          check "@media (prefers-color-scheme: light)" in svg
          check "fill: #7040a0" in svg
        else:
          check "prefers-color-scheme" notin svg
        check "/favicon-32x32.png" in html
        if theme notin ["Nitter", "Unknown"]:
          let css = readFile("public/css/themes/" &
                             theme.toLowerAscii.replace(" ", "_") & ".css")
          check "--accent: " & color.toLowerAscii in css.toLowerAscii
        elif theme == "Nitter":
          check "$accent: " & color in readFile("src/sass/include/_variables.scss")

    test "automatic theme favicons follow the system color scheme":
      for (theme, darkColor) in {
        "Auto": "#ff6c60",
        "Auto (Twitter)": "#1B95E0"}:
        var preferences = defaultPrefs
        preferences.theme = theme
        let html = renderMain(renderError("test"), requestFor("/"), cfg, preferences)
        let prefix = "data:image/svg+xml,"
        let start = html.find(prefix)
        require start >= 0
        let finish = html.find('"', start)
        require finish > start
        let svg = decodeUrl(html[start + prefix.len ..< finish], decodePlus=false)
        check "fill=\"#1DA1F2\"" in svg
        check "@media (prefers-color-scheme: dark)" in svg
        check "fill: " & darkColor in svg

    test "Dracula keeps its dark palette and provides a light palette":
      let css = readFile("public/css/themes/dracula.css")
      let lightStart = css.find("@media (prefers-color-scheme: light)")
      require lightStart > 0
      check "--bg_color: #282a36" in css[0 ..< lightStart]
      check "--accent: #bd93f9" in css[0 ..< lightStart]
      check "--bg_color: #f0eef5" in css[lightStart .. ^1]
      check "--accent: #7040a0" in css[lightStart .. ^1]

  when declared(parseTwitterLink):
    proc submitSearch(input: string; navbar = false): ResponseData =
      waitFor linkOnlySearch.matcher(requestFor(
        "/search?q=" & encodeUrl(input) & (if navbar: "&lookup=1" else: "")))

    test "disabled search redirects mentions and x.com content links":
      for (input, destination) in {
        "@elonmusk": "/elonmusk",
        "  @Example_123  ": "/Example_123",
        "https://x.com/example/status/123?s=20&t=AbCdEf": "/example/status/123",
        "twitter.com/example/status/123/photo/1": "/example/status/123",
        "https://X.com/example/media?view=grid#photos": "/example/media",
        "https://x.com/i/lists/123": "/i/lists/123"}:
        let response = submitSearch(input)
        check response.code == Http303
        check response.headers.get.toTable["Location"] == destination

      for input in ["ordinary search", "", "@", "@@example", "elonmusk",
                    "@home", "@abcdefghijklmnop",
                    "https://example.com/example/status/123",
                    "https://x.com.evil.example/example",
                    "https://x.com:443/example",
                    "https://x.com//evil.example",
                    "https://x.com/i/..//evil.example",
                    "https://x.com/example\r\nSet-Cookie: a=b",
                    "https://x.com/example/caf%C3%A9",
                    "https://x.com/home",
                    "https://x.com/settings/account"]:
        let response = submitSearch(input)
        check response.code == Http200
        check "Search disabled" in response.content

    test "disabled search treats bare words as usernames only from the navbar field":
      for (input, destination) in {
        "elonmusk": "/elonmusk",
        "@elonmusk": "/elonmusk",
        "abcdefghijklmno": "/abcdefghijklmno"}:
        let response = submitSearch(input, navbar=true)
        check response.code == Http303
        check response.headers.get.toTable["Location"] == destination

      for input in ["ordinary search", "", "home", "Settings",
                    "abcdefghijklmnop", "example-name", "example/name",
                    "example\r\nSet-Cookie"]:
        let response = submitSearch(input, navbar=true)
        check response.code == Http200
        check "Search disabled" in response.content

    test "disabled search offers a username or link field while enabled search stays unchanged":
      for path in ["/", "/search", "/about"]:
        let html = renderMain(renderError("test"), requestFor(path), cfg)
        check "User or x.com link" in html
        check "name=\"lookup\"" in html
        check "Search or paste link" notin html
      var enabled = cfg
      enabled.enableSearch = true
      let html = renderMain(renderError("test"), requestFor("/about"), enabled)
      check "Search or paste link" in html
      check "name=\"lookup\"" notin html

    test "enabled search retains username mention redirects":
      cfg.enableSearch = true
      defer: cfg.enableSearch = false
      let response = waitFor linkOnlySearch.matcher(requestFor("/search?q=%40example"))
      check response.code == Http303
      check response.headers.get.toTable["Location"] == "/example"

  test "locked proxy preferences ignore cookies and URL overrides":
    var cfg = newConfig()
    cfg.setSectionKey("Preferences", "proxyVideos", "false")
    cfg.setSectionKey("Preferences", "proxyVideosLock", "true")
    cfg.setSectionKey("Preferences", "proxyImages", "true")
    cfg.setSectionKey("Preferences", "proxyImagesLock", "true")
    updateDefaultPrefs(cfg)
    let
      cookies = {"proxyVideos": "on", "proxyImages": "off"}.toTable
      params = {"proxyVideos": "true", "proxyImages": "false"}.toTable
      locked = getPrefs(cookies, params)
    check not locked.proxyVideos
    check locked.proxyImages
    check encodePrefs(locked).len == 0
    check getPicUrl("https://pbs.twimg.com/media/photo.jpg", locked.proxyImages)[0 .. 4] == "/pic/"

    cfg.setSectionKey("Preferences", "proxyVideosLock", "false")
    cfg.setSectionKey("Preferences", "proxyImagesLock", "false")
    updateDefaultPrefs(cfg)
    let unlocked = getPrefs(cookies, params)
    check unlocked.proxyVideos
    check not unlocked.proxyImages
    check getPicUrl("https://pbs.twimg.com/media/photo.jpg", unlocked.proxyImages) ==
      "https://pbs.twimg.com/media/photo.jpg"

  when declared(setProxyImages):
    test "images remain proxied independently of video streaming":
      setHmacKey("test-key")
      setProxyEncoding(false)
      setProxyVideos(false)
      setProxyImages(true)
      check getPicUrl("https://pbs.twimg.com/media/photo.jpg")[0 .. 4] == "/pic/"
      check getVidUrl("https://video.twimg.com/video.mp4") ==
        "https://video.twimg.com/video.mp4"
      setProxyVideos(true)
      setProxyImages(false)
      check getPicUrl("media/photo.jpg") == "https://pbs.twimg.com/media/photo.jpg"
      check getVidUrl("https://video.twimg.com/video.mp4")[0 .. 6] == "/video/"

  test "feature controls disable corresponding RSS feeds without disabling lists":
    let path = getTempDir() / ("nitter-features-" & $getCurrentProcessId() & ".conf")
    defer: removeFile(path)
    writeFile(path, "[Config]\nenableSearch = false\nenableProfiles = false\n")
    let (cfg, _) = getConfig(path)
    check not cfg.enableSearch
    check not cfg.enableProfiles
    check not cfg.enableRSSSearch
    check not cfg.enableRSSUserTweets
    check not cfg.enableRSSUserReplies
    check not cfg.enableRSSUserMedia
    check not cfg.enableRSSUserArticles
    check cfg.enableRSSList
