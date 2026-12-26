# The Airclone website

Hand-written HTML, CSS and a little JavaScript. No framework, no packages, and the site itself loads nothing from
another server. How it should look and sound is in [DESIGN.md](DESIGN.md).

## Build and look at it

You need [Node](https://nodejs.org/) 20 or newer, and nothing else.

```bash
node website/build.mjs         # writes website/out, and checks every link, anchor and picture
node website/tools/serve.mjs   # shows it on this computer, with the headers of headers.txt
```

You can also open `website/out/index.html` without a server. All links are relative, so the site works on any address, in a
sub-folder and from a disk.

The build stops and says what is wrong when a link inside the site leads nowhere, a link or picture leads out of the repo, a picture is missing or has no description or
size, something is loaded from another server, or a page has a script or style that `headers.txt` would block. It never goes to
the internet.

## Where the texts come from

| Page | Source |
| :--- | :--- |
| `index.html` | [index.html](index.html), [style.css](style.css), [demo.js](demo.js), [assets](assets) |
| `guide/*.html` | [docs/guide](../docs/guide) of this checkout. **Never edit the text here**: change the guide and build again |
| `guide/index.html` | The table in [docs/guide/README.md](../docs/guide/README.md), the questions in [pages/questions.json](pages/questions.json), and "Help and contact" in [pages/help.html](pages/help.html). The App Store sends people to this page for support, so that part has to stay |
| `downloads.html` | The table under "Downloads and price" in [README.md](../README.md), what each file is for in [pages/downloads.json](pages/downloads.json), sizes and checksums in [pages/release.json](pages/release.json) |
| `privacy.html` | [PRIVACY.md](../PRIVACY.md) |
| `404.html` | [404.html](404.html) |

- The header, the foot, the pines above it and the icons of all pages are taken from `index.html`.
- [pages/corrections.json](pages/corrections.json) puts a few sentences of the guide right that are known to be wrong, and says why.
  It is for the time until `docs/guide` itself is right: the build names each one, and says when it is no longer needed.
- Links in the guide to a file that is a page here stay on the site. Links to other files of the repo go to GitHub.
- The order of the chapters is in [site.json](site.json). A new chapter appears by itself at the end, and the build tells you.
- A new download in `README.md` must get a line in `pages/downloads.json`, or the build stops.
- A new way to install (a store, Homebrew, Flathub, F-Droid) is also named on the home page, in the bar of its system. If it works before
  the next release, `pages/corrections.json` adds it to the texts of the newest one, so that the site does not have to wait.
- [docs.css](docs.css) and [docs.js](docs.js) belong to the guide, the downloads and the privacy page. Their class names begin with `d-`.

**After a release:** `node website/tools/release.mjs` reads the sizes and checksums of the newest release from GitHub. Look at
the change in `pages/release.json`, then build.

**After a picture of the guide changed:** take its line out of `special` in [tools/pictures.mjs](tools/pictures.mjs), if it has one
(there stand pictures with a note, or of which only a part is shown). Then `node website/tools/pictures.mjs` makes
the small copies again (needs `ffmpeg`). Until then the build uses the original picture, which is larger but right.

## Put it online

The site is on **GitHub Pages** at <https://airclone.app/>, behind Cloudflare. The workflow
[website.yml](../.github/workflows/website.yml) builds and checks it for every change on `main`, and after a release became the
latest one.

- **The switch:** it goes online only while the repository variable `WEBSITE_LIVE` is `true`. Without it the workflow only builds
  and checks. To stop publishing: `gh variable set WEBSITE_LIVE --body false`. What is online stays as it is then.
- **By hand:** `gh workflow run website.yml`.
- **Which texts:** the pages and the privacy page come from `main`. The guide and the downloads come from the newest release
  (`--texts=DIR`), because `docs/guide` on `main` already describes the next version. A change of the guide is online after the
  next release.
- **To see it as it will be online:** `node website/build.mjs --address=https://airclone.app/`, then `node website/tools/serve.mjs`.
  With an address the pages get their canonical address and the data for link previews, and `sitemap.xml` and `robots.txt` are
  written.

**The security policy** is in [headers.txt](headers.txt). GitHub Pages can't send headers of our own, so with an address each page
carries the policy itself. It lets Cloudflare's visitor statistics through and nothing else from outside. Rocket Loader and Email
Address Obfuscation at Cloudflare must stay off: they put scripts into the pages, and the policy blocks them.

**The domain** (Cloudflare, SSL/TLS mode "Full", not "Full (strict)", and "Always Use HTTPS" on):

| Type | Name | Content |
| :--- | :--- | :--- |
| CNAME | `@` and `www` | `gigaionllc.github.io` |
| TXT | `_github-pages-challenge-GigaionLLC` | The code from GitHub, organization settings, Pages. Keep it: it stops others from using the domain |

GitHub and Cloudflare see the addresses of visitors. [PRIVACY.md](../PRIVACY.md) says so: change it there if the hosting changes.
