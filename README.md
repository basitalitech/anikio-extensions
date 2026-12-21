# Anikio Extensions

Anikio-compatible Lua extensions rebuilt from the [yuzono/anime-repo](https://github.com/yuzono/anime-repo) catalog (originally for Aniyomi/Mihon-style apps), adapted for the Anikio PS Vita app.

## Install

In Anikio: **Extensions → Select → Add repository** and enter:

```
basitalitech/anikio-extensions
```

Or copy individual `.lua` files to `ux0:data/anikio/extensions/manual/`.

## Notes

- Only non-torrent, non-debrid/drive/media-server sources are ported.
- NSFW sources are marked `"nsfw": true` and respect Anikio's adult-content filter.
- Some sources may be region-blocked, down, or changed since packaging; open an issue if one breaks.
- These are unofficial ports. All content belongs to the original sites.

## License

GPL-3.0 (see LICENSE in the main Anikio repo). Extension scripts are provided for interoperability with Anikio's extension API.
