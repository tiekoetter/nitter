import std/[os, parsecfg, strutils, tables, unittest]
import markdown
import config, formatters, prefs, types, utils

suite "Fork customizations":
  test "Markdown rendering and HTML stripping work together":
    check stripHtml(markdown("**hello**")).strip == "hello"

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
