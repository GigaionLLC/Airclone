# Microsoft Store CI submission — as-built setup runbook

**Purpose:** reproduce, from nothing, the credential that lets CI submit Airclone's MSIX to the
Microsoft Store — for a new Partner Center account, a rotated secret, or a different app.
**Status:** automatic **`mode: submit`** with an explicit price tier since 2026-11-08 (first run:
v0.31.1; the live price is checked after each publish). `mode: stage` + Submit in Partner Center
remains the manual route. A commit without the explicit tier published the app free (§0, and
AGENT.md rule 10). Read §0 in full before touching anything about pricing.
**Related:** [`dev/windows-signing-and-store.md`](windows-signing-and-store.md) §2 (the manual
submission runbook + as-built account facts) · [`docs/store/README.md`](../docs/store/README.md) (the
store hub) · [`dev/play-ci-setup.md`](play-ci-setup.md) (the same job for Google Play — read it too,
the shape is nearly identical).

> **This repo is public.** Every account-specific value below is a `<placeholder>`. Never commit the
> tenant id, client id, client secret, Seller ID, Store ID, or the publisher GUID. Real values live
> in GitHub secrets/variables and private notes — nowhere else. A *published* product's Store ID is
> public in its Store URL, so it is not a secret, and it is **not** out of the tree: `tool/store_submit.py`
> carries it in the `--app-id` help text and in its own usage example (`--app-id` is required; CI passes it from `STORE_APP_ID`). That is deliberate and harmless
> — but do not read the rule above as "nothing identifying is ever in the tree", because that is not
> what the tree says, and a rule stated more strictly than it is kept is one nobody trusts.

---

## 0. What we are building, and what it cannot do

| Piece | Effect |
| :--- | :--- |
| Entra (Azure AD) app registration + client secret | the identity CI authenticates as |
| That app added in **Partner Center** with the **Developer** role (§3 — *not* Manager) | what lets the identity touch *this* Store account |
| `STORE_*` secrets + `STORE_APP_ID` variable | how CI receives it |
| [`submit-msstore.yml`](../.github/workflows/submit-msstore.yml) | the button that submits, run from the Actions tab |

**Submission is deliberately NOT automatic.** A tag builds and attaches `airclone.msix` to the
GitHub release — **unsigned by design**, because Partner Center signs the package; the executables
*inside* it (`airclone.exe`, `rclone.exe`) are Azure-signed. A human then runs *Submit to Microsoft
Store* against that tag. This mirrors
[`promote-play.yml`](../.github/workflows/promote-play.yml), and matters more here than on Play:
Microsoft certification takes **days**, and a bad submission burns a review cycle — this app has
already lost cycles to package-identity rejections (v0.6.0, 4×) and policy 10.2.5.

The workflow downloads the MSIX **from the release** rather than rebuilding, so what gets certified
is the exact package that was tested, and it refuses a missing or zero-byte package before Partner
Center ever sees it. Unsigned also buys a repair: a package whose identity is wrong can be corrected
with `makeappx unpack` / `pack` instead of rebuilt — see
[`windows-signing-and-store.md`](windows-signing-and-store.md) §2c.

> The old `STORE_PUBLISH_ENABLED` master switch is **retired**. It existed to keep an
> automatic-on-tag submission dormant; with submission behind a manual dispatch there is nothing to
> gate — the workflow simply refuses to run without credentials.

> ## ⚠️ Why this does not use `msstore publish`
>
> The obvious tool is the Microsoft Store Developer CLI. **It cannot update a paid product.** Proven
> on 2026-08-17 submitting v0.6.7: authentication and identity were fine, the CLI found the app,
> created a submission, retrieved it — and then stopped with
>
> > **App updates are supported only for Free products.**
>
> Airclone is not free; it carries the Store listing price that funds the signing certificates. No
> amount of credential work changes that, and making the app free is a **pricing decision, not an
> engineering one** — it would defund the certs.
>
> Note the ordering trap, because it bites even when you are only experimenting: **the CLI creates a
> submission before it discovers it cannot finish one.** A failed attempt can leave a pending draft,
> and a pending submission blocks the next one. (In the v0.6.7 attempt nothing was actually left
> behind — Partner Center still offered "Start update" — but do check.)
>
> ## ⛔ A commit through the API must send the price as an explicit tier
>
> This is the most expensive lesson in this repo. On **2026-08-17** v0.6.8 was committed through the
> REST API with the price left out, passed certification, and **published at $0** against a live
> price of $1.49. Once a submission reaches *Publishing* it cannot be cancelled by anyone; the listing
> stayed free for the entire certification cycle of the correction.
>
> | `pricing.priceId` sent | Result |
> | :--- | :--- |
> | back as received (`Base`) | `'Base' is not a valid PriceId for base price` |
> | whole `pricing` object omitted | `Pricing data was not provided in the request` |
> | `priceId` dropped | accepted, reads back `Free`. **PUT only** (a staged draft): harmless, Partner Center still showed $1.49 across 240 markets. **Commit: published at $0** |
> | explicit tier **`Tier1017`** ($1.49) | **works.** What [`tool/store_submit.py`](../tool/store_submit.py) sends since 2026-11-08. v0.31.1: read back `Tier1017`, Partner Center showed $1.49 across 240 markets, published at **1.49 USD** about 25 minutes after the commit |
>
> Advanced-pricing tiers are `Tier1012` ($0.99) up in $0.10 steps to `Tier1102` ($9.99) (Microsoft's
> Pricing-resource docs; the `msstore` CLI's `--priceId` option, its PR #175 of 2026-09-21, handles
> the same `Base` problem the same way). The tool refuses to commit unless the tier reads back exactly,
> markets/trial/sales match the live submission, and the live product is on the advanced model; it
> checks the model before creating anything, so that refusal leaves no draft behind. **Do not loosen
> those checks to unblock a release.**
>
> A contradiction between two observations (draft at $1.49, committed at $0) was once read as "the
> earlier alarm was a false positive". It was a missing variable: stage vs commit.
>
> ### Check the live price
>
> After every automatic publish, read the public catalog (no credentials):
>
> ```bash
> python tool/msstore_price.py --version 0.31.1
> ```
>
> It prints the live purchase price of the non-trial SKU and the live package version, and exits 0
> only at 1.49 USD (2026-11-08: `1.49 USD`, `0.31.1.0`). The catalog always lists a trial SKU and
> License/Redeem entries at 0.0, even with no free trial configured; the script ignores those.
> **Exit 1 (`PRICE WRONG`) means the app reads free or mispriced: tell Jake at once**; the price is
> fixed in Partner Center → Pricing and availability.
>
> `STORE_SELLER_ID` is not read by `store_submit.py` (the REST API takes no seller id) but is kept
> set, since it costs nothing and Partner Center tooling asks for it.

**What automation does NOT do:**

- **It cannot create the first submission.** The Store submission API updates an app that already has
  a completed submission. Listing copy, screenshots, age rating and the privacy-policy URL must
  already exist, done by hand once.
- **It cannot change the website, support or privacy policy address.** Microsoft ignores those in the
  API (§5, *The listing*). They are set by hand in Partner Center → *Properties*.
- **It does not make certification faster.** Play publishes in minutes; Microsoft review takes days,
  and this app has already burned cycles on identity rejections (v0.6.0, 4×) and a policy 10.2.5
  rejection. Automation makes *submitting* cheap — a bad submission still costs a review cycle.

---

## 1. Create the CI identity (Entra app registration) ✅

A **dedicated** app registration, separate from the code-signing identity: a leaked publishing secret
then cannot sign binaries, and either can be rotated without disturbing the other.

```powershell
az ad app create --display-name "<Org>-StoreSubmit" --sign-in-audience AzureADMyOrg
az ad sp create --id <appId>
az ad app credential reset --id <appId> --years 2   # prints the secret ONCE
```

> **Gotcha — `AADSTS530035: Access has been blocked by security defaults`.** A tenant with Security
> Defaults enabled (the Microsoft-managed baseline) refuses this Graph admin operation from a cached
> `az` session. The remedy is **not** more device-code flags — Security Defaults blocks the
> *device-code flow itself*. [`dev/microsoft-account-setup.md`](microsoft-account-setup.md) §5 owns
> the answer and the fallback that actually worked here (plain `az login`; then, when this tenant
> refused that too, the Entra portal UI).
>
> Wherever you do use a device code, **it is short-lived** — it polls for roughly 15 minutes and then
> exits 1 with `AADSTS70016: ... Authorization is pending`, which reads like a failure but only means
> nobody entered it in time. Start the command when you are actually at a browser, not in advance.

### 1a. The secret expires — there is no "never"

Entra no longer offers a non-expiring client secret, and **Custom does not get you around it**.
Choosing Custom and entering a far-future end date makes the portal state the rule outright:

> The value must be between 8/16/2026 and 8/16/2028.

So the ceiling is exactly **24 months** whichever route you take — presets (90 / 180 / 365 / 545 /
730 days) or Custom. This credential must be rotated; the only question is whether that is a known
date or a surprise.

Two UI quirks in the Custom flow, both of which look like the form is broken:

- **Start is required.** With only End filled, **Add stays greyed out** and nothing says why.
- **Validation is stale until blur.** After correcting the date the error message persists and Add
  stays disabled until you click elsewhere. Click away, then look again.

| | |
| :--- | :--- |
| Created | **2026-08-17** (description `github-actions-ci`) |
| Expires | **2028-08-17** (the maximum Entra allows) |

> **Set it through a pipe, and strip the newline.** The first secret here was pasted through a
> PowerShell stdin pipe, and PowerShell appends `\r\n` — a secret carrying a stray carriage return
> fails authentication *identically* to a wrong one, with no hint that whitespace is the problem.
> Use Git Bash and `tr` so the value goes from Entra to GitHub without ever being displayed:
>
> ```bash
> az ad app credential reset --id <appId> --years 2 --display-name "github-actions-ci" \
>   --query password -o tsv | tr -d '\r\n' | gh secret set STORE_CLIENT_SECRET --org <org> \
>   --visibility selected --repos <repo>
> ```
>
> **`credential reset` replaces every existing secret on the app** — there is no confirmation, and
> `--append` is what you want if you meant to add one alongside. Here replacing was the intent.

**Rotation (5 minutes, no CI change):** Entra → the app → *Certificates & secrets* → **New client
secret** → copy the Value → `gh secret set STORE_CLIENT_SECRET --org <org> --visibility selected
--repos <repo>` → delete the old secret. Nothing else moves: the client id, tenant id and Partner
Center grant are unaffected.

**Why not something that never expires:**

- **Federated credentials (GitHub OIDC)** would remove the secret entirely — nothing to rotate, ever.
  Blocked today because `msstore reconfigure` takes `--clientSecret`; the Store CLI cannot consume a
  federated token. Revisit if that changes: it is strictly better than any rotation schedule.
- **A certificate credential** can outlive 2 years, but the CLI wants a secret here too.

The symptom of a lapsed secret is an auth failure at submission time — annoying, but it cannot break
a release: submission is a separate manual workflow, so builds and GitHub releases keep working.

## 2. FIRST: associate an Entra tenant with the Partner Center account ✅

**Do this before anything else in Partner Center.** Azure AD applications can only be added under an
*associated tenant*, so without one there is nothing to grant the CI identity.

**Symptom when it is missing** (this is what we hit, and it reads like a broken login):

> *Account settings → User management* says "You are currently signed in as `<you>`. To manage
> users, sign in with your **associated** Microsoft Entra ID credentials", and the "Sign in with
> Microsoft Entra ID" button loops — you authenticate successfully and land back on the same page,
> forever.

It is not a credential problem. **Check *Account settings → Tenants*: if "Current tenant
associations" is an empty table, that loop can never resolve** — you are being asked to sign in
against an association that does not exist.

Likely root cause: the Partner Center account is signed in with a **Microsoft account (MSA)** while
the Entra work account has the *same email address*. They look identical and are different
identities.

**Fix (free — associating an existing tenant costs nothing, and Entra ID Free needs no
subscription):** *Account settings → Tenants* → the **`...`** overflow next to "Create Microsoft
Entra ID" → **Associate Microsoft Entra ID**, then sign in as a **global admin of that tenant**.

> **Do not click "Create Microsoft Entra ID"** — it sits immediately left of the overflow and makes a
> NEW tenant instead of associating the one your app registration already lives in.

> **Automation note:** these account pages render inside an **iframe**, so DOM queries from the top
> document return nothing and the `...` overflow does not respond to synthetic clicks. This step is
> hand-driven; budget a minute for it rather than scripting it.

Associating a tenant grants its users access to the developer account, and removing it later strips
those users and their permissions — so it is a deliberate, admin-level decision, not a formality.

> **URL gotcha:** the page is `/dashboard/account/v3/**tenantmanagement**`. The obvious
> `/dashboard/account/v3/tenants` renders Partner Center's *"Sorry, we couldn't find that page"*,
> which looks like a permissions problem and is not.

### 2a. What made this hard here — one identity, three meanings

Worth reading before touching any of it, because the same string `<the builder's work address>` named **three
different identities** during this setup and the errors never say which one is being refused:

1. a **Microsoft account (MSA)** — the personal identity that *owns the Partner Center account*;
2. an **`#EXT#` guest** in the work tenant — that MSA invited in, which is what an early attempt
   signed in as, and why the association was refused;
3. a **native member** of the work tenant — what actually works.

Two tenants existed, and the custom domain was initially verified on the wrong one. A custom domain
can be verified in **exactly one tenant at a time**, so the fix is to move the domain, not to
duplicate it. The end state:

- one surviving workforce tenant, holding the custom domain, the Azure subscription, the
  **code-signing** account, and the CI app registration;
- Partner Center associated with **that** tenant;
- the second tenant deleted, having held nothing — verified before deleting, not assumed.

**Check before deleting any tenant:** `az account list --all` shows which tenant the Azure
subscription (and therefore Azure Artifact Signing) lives in. Deleting the tenant that holds it would
take **Windows code signing** down with it, which is a far worse outcome than a Store lane that does
not submit yet.

> **`az account list --all` is not a tenant-emptiness check.** It lists *subscriptions*. App
> registrations, enterprise apps and service principals are not subscriptions and do not appear in
> it, so a tenant can look empty by that command and still hold the identity your CI authenticates
> as — which dies with the tenant, silently, with no warning at delete time.
>
> **Before deleting a tenant, also list its app registrations** (Entra → App registrations → *All
> applications*). And record the tenant id of every registration you create: an app registration and
> the `STORE_TENANT_ID` you authenticate against must be the same directory, and nothing in the
> GitHub secret *names* records which directory that was.
>
> Here the registrations happened to be in the surviving tenant and nothing was lost — but that was
> luck, not verification. Confirm with `az ad app list --all -o table` after signing in to the
> tenant you intend to keep, before deleting the other one.

> **A dead portal session lies about which tenant exists.** After the deletion, the Entra admin
> center failed with `AADSTS90002: Tenant <id> not found` — because the browser session was still
> pinned to the deleted tenant, not because anything was wrong with the surviving one. That error is
> about your *session*, and it is easy to mistake for evidence that resources were destroyed. Sign in
> again against the surviving tenant before drawing any conclusion from it.

**Confirm the association took** without trusting the tenants page alone: *Account settings → Legal
info* lists **Microsoft Entra tenants**, and the tenant table shows the tenant id — it must match
`STORE_TENANT_ID` exactly. A different id means a different directory was associated, and the CI
credential will authenticate fine and then be refused.

## 3. Grant it Store access — Partner Center (browser, no API exists) ✅

Partner Center → **Account settings → User management → Microsoft Entra applications** → add the app
from step 1 with the **Developer** role.

> **Developer, not Manager — verified, and this runbook previously said otherwise.** Microsoft's
> guidance commonly names Manager, but Manager grants "complete access to account features except tax
> and payout… can manage users, roles, and tenants", which is a lot of authority to hand a CI secret.
> Developer is scoped to exactly what publishing needs — "can upload packages and submit apps and
> add-ons" — and `msstore apps list` succeeds with it, returning the real listing. Least privilege
> wins here; escalate only if a future CLI operation genuinely needs more.

> User management demands a *second* sign-in — "You are currently signed in as `<you>`. To manage
> users, sign in with your **associated** Microsoft Entra ID credentials". That is the work account
> from §2a, not the MSA you browsed in with. With a tenant associated this resolves; without one it
> loops forever (§2).

**The same create-vs-select trap as §2.** *Add Microsoft Entra application* opens a dialog offering
**Create Microsoft Entra application** (makes a brand-new registration) and **Add Microsoft Entra
application** (selects an existing one). Pick the second — the first silently gives you a second app
that your `STORE_CLIENT_ID` knows nothing about.

The picker lists every app registration in the associated tenant, which doubles as a check that
Partner Center is reading the directory you think it is: if the app you created in §1 is not in that
list, the tenant association points somewhere else. Tick **only** the StoreSubmit app — leaving the
signing app out is the whole point of having two (§1).

Saving takes ~10s behind a "Saving. Do not close." spinner, then the app appears **twice**, once as
`Microsoft Entra Apps` and once as `Service Principal`. That is normal, not a double-add.

Capture, while there:

- **Seller ID** → *Account settings → Legal info*, under **Publisher IDs** (an 8-digit number,
  listed beside "User Id" and "Windows publisher ID"). This becomes `STORE_SELLER_ID`.
- **Store ID** → the app's identity page. This becomes `STORE_APP_ID`.

## 4. GitHub configuration ✅

Org-level (`GigaionLLC`), visibility Selected → Airclone, matching the existing signing secrets:

```powershell
$ORG="GigaionLLC"
gh secret   set STORE_TENANT_ID       --org $ORG --visibility selected --repos Airclone --body "<tenant>"
gh secret   set STORE_CLIENT_ID       --org $ORG --visibility selected --repos Airclone --body "<appId>"
gh secret   set STORE_CLIENT_SECRET   --org $ORG --visibility selected --repos Airclone --body "<secret>"
gh secret   set STORE_SELLER_ID       --org $ORG --visibility selected --repos Airclone --body "<sellerId>"
gh variable set STORE_APP_ID          --org $ORG --visibility selected --repos Airclone --body "<storeId>"
```

There is no master switch to set last: submission is a manual dispatch, so all five can be staged
whenever they are known. The workflow refuses to start if `STORE_CLIENT_SECRET` or `STORE_APP_ID` is
missing.

## 5. What CI runs ✅

[`submit-msstore.yml`](../.github/workflows/submit-msstore.yml), by hand from the Actions tab. It
downloads the MSIX from the chosen release, checks its package identity, then runs
[`tool/store_submit.py`](../tool/store_submit.py). There is no dry-run checkbox — a three-way `mode`
input decides how far it goes:

| `mode` | What it does |
| :--- | :--- |
| **`dry-run`** (default) | authenticates and reads the app's real state — pending submission, last published submission, both pricing blocks — and **creates nothing** |
| **`stage`** | `--stage`: uploads the package and leaves an editable draft for a human to submit in Partner Center (the manual route) |
| **`submit`** | `--commit`: full automatic submission. Sends the price as `Tier1017` and refuses unless it reads back (§0, AGENT.md rule 10). The normal route since 2026-11-08 |

The script walks the REST flow, each step depending on the last. `--stage` runs it as far as the
upload and stops; the last two rows belong to `--commit` alone:

| Step | Why it matters |
| :--- | :--- |
| token (client credentials, `resource=…devcenter…`) | the only place a wrong tenant/app/secret shows up |
| `GET /applications/{id}` | reads real state; **refuses if a submission is already pending** |
| `POST /submissions` | clones the last published submission — age rating, other languages and everything not named below carry over untouched |
| `PUT /submissions/{id}` | old packages → `PendingDelete`, new one → `PendingUpload`; the English listing; the explicit price tier |
| `GET /submissions/{id}` | price and listing must read back as sent |
| `PUT` the zip to the SAS URL | `x-ms-blob-type: BlockBlob`; holds the package and the new screenshots |
| `GET /submissions/{id}` again (`--commit` only) | the same check of price and listing, right before the commit |
| `POST /commit` (`--commit` only) | hands it to certification |
| `GET /status`, bounded poll (`--commit` only) | catches an immediate rejection; certification itself takes **days**, so polling to completion is pointless |

### The listing

Since 2026-12-23 every submission also sets the `en-us` listing, from the files on `main`
([`tool/msstore_listing.py`](../tool/msstore_listing.py)). `update_listing: false` (`--keep-listing`)
leaves it alone. Check the files without any network: `python tool/msstore_listing.py` (CI does).

| From | API field | Limit |
| :--- | :--- | :--- |
| `## Description` | `description` | 10,000 characters; one of the first two lines must say "Visual C++ runtime" (policy 10.2.4.1) |
| `## Short description` | `shortDescription` | 270 (the Store takes 1,000, but shows 270 in some places) |
| `## Product features` | `features` | 20 lines of 200 |
| `## Keywords` | `keywords` | 7 of 40, 21 words together |
| `## Copyright and trademark info` | `copyrightAndTrademarkInfo` | 200 |
| `## Applicable license terms` | `licenseTerms` | 10,000 |
| `screenshots/*.png` + `screenshot-captions.txt` | `images`, type `Screenshot` | 1 to 10 pictures, 1366x768 to 3840x2160, 50 MB; caption 200 |
| `## Website address`, `## Support address`, `## Privacy policy address` | `websiteUrl`, `supportContact`, `privacyPolicy` | **ignored by Microsoft**, see below |

- **The three addresses are set by hand:** Partner Center → the product → *Properties*. Microsoft's
  [listing resource](https://learn.microsoft.com/en-us/windows/uwp/monetize/manage-app-submissions#base-listing-object)
  calls the fields obsolete: "If you set this value, it will be ignored." The tool sends them anyway,
  never claims that they arrived, and prints what to type. On 2026-12-23 the public catalog showed
  another website of ours and no support address at all.
- **Old screenshots are marked `PendingDelete`, not left out.** Microsoft's own
  [StoreBroker](https://github.com/microsoft/StoreBroker) does it that way, because a picture that is
  only left out stays in the Store. The two store logos are not touched.
- **A screenshot's name in the ZIP has a piece of its content's hash**, so a changed picture is always a
  new file. When names, order and captions are the same as live, no picture is sent.
- **Other languages are never changed or removed.** The read-back is compared with what was sent, for
  every language: all texts, "What's new", the title, and the pictures with their order and captions.
  The run stops if anything is missing or different. `update_listing: false` does not switch this off.
- **A half-merged file is refused**: conflict markers in the listing, the captions or the release notes,
  or a block that lost its closing fence and would take the next section along.
- **A create call without a clear answer** (no answer, a 5xx, no id) can leave a draft that the run cannot
  name, so it does not delete anything. The log says `A draft may exist`: look with `mode: dry-run`.
- **A run that fails deletes its own draft**: a refused price, a text that did not arrive, a failed
  upload, a cancelled job, a commit that Microsoft refused. It never deletes a submission it did not
  create, nor one that Microsoft has accepted. If the delete fails three times the log says
  `COULD NOT BE DELETED`: remove it with `mode: dry-run` and `delete_pending: true`.

### Driving Partner Center without losing your work

Every one of these cost time on 2026-08-17:

- **Use a viewport ≥ 1400px wide.** Below that Partner Center overlays its nav on top of the content:
  clicks land on the nav instead of the button, modules render blank, and it all looks like the page
  is broken. Two *Save draft* clicks were silently swallowed this way. Widening fixes it — the same
  root cause hid the "Associate Microsoft Entra ID" button behind a dead `...` menu.
- **Saving gives no confirmation.** After *Save draft* the app returns to the overview whether or not
  anything was written. **Re-load the module and re-read the value** — that is the only proof.
- **Module status labels track configuration, not binaries.** A submission with a freshly uploaded
  MSIX still reads *Packages: Unchanged*. A real pricing edit does flip to *Pricing and availability:
  **Updated***, so the label is meaningful for module edits and meaningless for uploads.
- **The pricing module lives at `/submissions/<id>/availability`**, not `/pricing`. The obvious URL
  silently redirects to the overview.
- **An expired session renders blank panels rather than saying so.** If a module is empty, check for
  the "Sign in required" dialog before concluding the page is broken.

### Check discoverability, not just price

Separately discovered while fixing the price: the product was set to **"available but not
discoverable"** (direct link only), so it never appeared in Store search or browse. That is a
listing-level setting living in the same module, unrelated to any release, and it silently caps
discovery. Worth confirming whenever *Pricing and availability* is open.

### Superseding whatever is pending — the routine case, and the expensive one

**A pending submission blocks a new one**, and the script refuses rather than clearing it, because it
may be a listing edit somebody made by hand. `delete_pending: true` overrides that deliberately.

**Expect to use it on most releases.** The Store allows exactly **one** pending submission of any
kind, and we stage far more releases than we submit — so the draft the previous stage left behind is
usually still sitting in that slot, and the next `mode: stage` refuses until it is cleared. Throwing
away an uncommitted draft costs nothing. Throwing away one that a human has already **submitted**
costs its place in the review queue, so run a dry run first (§6) and read the status before setting
the flag: the two cases look identical from the outside and only the status tells them apart.

Microsoft review takes days, so a newer build *will* sometimes be ready while an older one is still
in certification. It must not have to wait: run the workflow with **`delete_pending: true`** and it
supersedes whatever is in flight. The tool deletes the pending submission, and if the API refuses —
which it does once certification has started — it cancels first and then deletes, the same thing the
**Cancel certification** button does in Partner Center. It does this only after the checks that can
still refuse the run (live price, English listing, our own files), so a refusal costs you nothing.

Superseding a submission in `PreProcessing` / `Certification` / `Release` throws away its review
progress and restarts the clock, so it is announced with a `::warning::` rather than done quietly.

> **Now tested, and it does NOT work for a submission in `Certification`.** `DELETE` returns **409**
> and the cancel endpoint does not rescue it. Delete-outright is proven only for `PendingCommit` and
> `Canceled`. For anything further along, **Partner Center's "Cancel certification" button is the only
> lever** — and it stops working the moment the submission reaches *Publishing*, after which nothing
> can stop it. Budget for that: the window to undo a bad Store submission is finite and unattended.

**Identity is checked before any of it** (`AppxManifest.xml` vs the `MSIX_*` repo variables), because
Partner Center validates the four identity fields in a fixed order and **the first failure masks the
rest** — fix one, resubmit, wait days, discover the next. That is how v0.6.0 burned four cycles.

> **`dotnet tool install --global MSStore.CLI` is dead**, if you ever go looking for the CLI path:
> the package is gone from nuget.org (absent from the flat container too, so removed rather than
> unlisted). The CLI itself still ships as release binaries via
> `microsoft/microsoft-store-apppublisher@v1.4` — but see the paid-product blocker in §0 before
> reaching for it.

## 6. Verification ✅

**How to read the current state: run a dry run.** Nothing in this repo is a live mirror of the Store,
and any "current state" written into a doc is wrong by the next submission. `submit-msstore.yml` with
`mode: dry-run` (any tag) authenticates for real, creates nothing, and prints what is true at that
moment — `app: <name> (<STORE_APP_ID>)`, any pending submission with its id and status,
`last published submission: <id>`, the pricing readback for the last-published and pending
submissions, and finally `DRY RUN — authenticated, app reachable, no submission created.` Do this
before every `delete_pending`, and before believing anything about what is live.

What was staged for a given release is recorded per release, submission ids included, in
[`dev/logs/agent-changelog.md`](logs/agent-changelog.md) — a dated log, which is where a fact like
that belongs. What happened to it *after* staging is not recorded anywhere and should not be: a
submission moves through certification on Microsoft's schedule, so any sentence in a doc claiming a
current state is wrong within days. Run the dry run and read it from the API.

First green dry run: **2026-08-17** (CLI era), `submit-msstore.yml` against `v0.6.7`. Verified by
reading the log, not by the green check (AGENT.md §9) — `airclone.msix` downloaded at 98,156,524
bytes, `reconfigure` passed its own auth test, and `msstore apps list` returned the real listing with
ProductId matching `STORE_APP_ID`. That lane no longer exists: the CLI was replaced by
[`tool/store_submit.py`](../tool/store_submit.py) (§0), so a green run today looks like the dry-run
output above, not like `apps list`.

**Two independent faults had to be fixed, and each masked the other:**

| Fault | Symptom | Fix |
| :--- | :--- | :--- |
| The Entra app was never added in Partner Center | `Really failed to auth` | §3 — the applications tab read "You have not added any Microsoft Entra applications yet" |
| The stored client secret was unusable | `Really failed to auth` — *identical* | §1a — rotated through a pipe with the newline stripped |

The lesson worth keeping: **`Failed to auth` is not a diagnosis.** It covers a missing app
registration, a wrong tenant, an unauthorised app, and a malformed secret, with no way to tell them
apart from the message. Work through the four candidates in order of what you can *prove* — `az ad
app list` proves the app exists, the Partner Center applications tab proves the grant, and only the
secret cannot be inspected, so rotate that last rather than first.

---

## Gotchas collected while doing this

- **Security Defaults blocks app registration from a cached token** (step 1) — the error names
  Graph, not the Store, which makes it look unrelated.
- **`az login` may be refused entirely**, and step 1 was therefore done in the **Entra portal UI**,
  which worked first time. [`microsoft-account-setup.md`](microsoft-account-setup.md) §5 owns that
  one and the `AADSTS530035` above it — both sign-in failures are written up together there, because
  they are told apart only by which of them you hit first.
- **Partner Center has two identities.** *Account settings → User management* refuses the Microsoft
  account you browse with and demands "Sign in with Microsoft Entra ID" — the work account. Expect a
  second sign-in specifically for the user-management pages.
- PowerShell mangles `az` failures: piping `2>&1 | ConvertFrom-Json` turns a readable `ERROR:` line
  into `Invalid JSON primitive`. Run the command plainly and read the error first.

### Handling the secret itself — a rule learned the hard way

**On a credentials page, never enumerate DOM inputs.** Avoiding a screenshot of the secret is not
enough: Entra keeps the real value in a hidden copy-to-clipboard input long after the visible table
truncates it, so a generic "list every input's value" query prints the full secret. That happened
during this setup and cost a freshly-created secret, which had to be deleted and replaced.

Query only the specific field you need, by label — or better, do the secret step by hand:

1. The person at the keyboard clicks **Add**, copies the Value, and runs
   `gh secret set STORE_CLIENT_SECRET --org <org> --visibility selected --repos <repo>` (it reads
   stdin, so the value never appears in a command line, a log, or an agent transcript).
2. Delete any superseded secret immediately — a secret that leaked anywhere is burned even if it was
   never used.
