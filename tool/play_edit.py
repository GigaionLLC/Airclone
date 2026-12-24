#!/usr/bin/env python3
"""One Google Play "edit": open it, use it, commit it or throw it away.

Shared by tool/play_listing.py and tool/play_images.py. What Google documents
(developers.google.com/android-publisher/edits, read 2026-12-23), and what it
means here:

* An edit is a private copy of the app's store page. Nothing changes until it is
  committed, and deleting it undoes everything.
* Each user has ONE open edit. Opening another one makes the first invalid, even
  when the new one only reads. All workflows here are the same user (the service
  account), so a report started while publish-play.yml uploads would break that
  upload. play-listing.yml looks for such runs first.
* A commit, or a change in Play Console, makes every other open edit invalid.
* A commit SENDS the change to review. It is not kept as a draft.
* With changes already in review, a commit cancels that review and sends all of
  it again, unless changesInReviewBehavior=ERROR_IF_IN_REVIEW. Here that is what
  is asked for, so a new picture can't throw a release out of the queue.
"""

from __future__ import annotations

import contextlib
import json
import sys

API = "https://androidpublisher.googleapis.com/androidpublisher/v3/applications"
UPLOAD = "https://androidpublisher.googleapis.com/upload/androidpublisher/v3/applications"
SCOPE = "https://www.googleapis.com/auth/androidpublisher"

# What to do when changes are in review already: our word -> Google's.
IN_REVIEW = {
    "refuse": "ERROR_IF_IN_REVIEW",
    "cancel-and-resubmit": "CANCEL_IN_REVIEW_AND_SUBMIT",
}


class PlayError(Exception):
    """Google refused a call. The text has its answer and what it means.

    `unsure` is True when the commit got no clear answer, so it may have arrived.
    """

    unsure = False


def session():
    """A signed-in session. Imported late, so the tests need no Google packages."""
    import google.auth
    from google.auth.transport.requests import AuthorizedSession

    try:
        creds, _ = google.auth.default(scopes=[SCOPE])
    except Exception as e:  # noqa: BLE001 - its own errors, which can't be named up there
        raise PlayError("no sign-in: the key in GOOGLE_APPLICATION_CREDENTIALS can't be used "
                        "(%s)" % type(e).__name__) from None
    return AuthorizedSession(creds)


def explain(what: str, status: int, body: str) -> str:
    """What an answer of Google means for the person who started the run."""
    text = body.lower()
    if "changesnotsentforreview" in text:
        if "must not be set" in text:
            return ("Google sends changes of this app to review by itself. Run it again "
                    "WITHOUT --not-sent-for-review.")
        return ("Google won't send this change to review by itself, usually because the last "
                "change was rejected. Look at Play Console, Publishing overview, first. Then run "
                "it again with --not-sent-for-review: the change is stored, and a person presses "
                "\"Send for review\" there.")
    if "changes_already_in_review" in text or "already have changes in review" in text:
        return ("Something of this app is in review now. Wait until it is through, then run it "
                "again. Or choose cancel-and-resubmit: that takes the review back and sends "
                "everything again, so a waiting release loses its place.")
    if status == 403 and what == "edits.commit":
        return ("The service account may prepare a store page but not publish it. Give it "
                "\"Manage store presence\" for this app in Play Console, Users and permissions "
                "(dev/play-ci-setup.md, step 5). Everything before the commit works without it.")
    if status == 403:
        return "The service account has no access to this app (dev/play-ci-setup.md, step 5)."
    if "edit" in text and any(w in text for w in (
            "expired", "deleted", "already been committed", "no longer valid", "not found",
            "invalid edit", "conflict", "concurrent")):
        return ("This edit is no longer valid. Somebody opened another one meanwhile: a second "
                "workflow, or a change in Play Console. Run it again when nothing else is going.")
    return ""


def check(resp, what: str) -> dict:
    """The answer as a dict, or PlayError with the full text of Google."""
    if not resp.ok:
        hint = explain(what, resp.status_code, resp.text)
        raise PlayError("%s failed [%s]\n%s%s" % (
            what, resp.status_code, resp.text.strip(), "\n\n" + hint if hint else ""))
    return resp.json() if resp.text.strip() else {}


def is_connection_error(e: Exception) -> bool:
    """No answer, or no sign-in. Google's own classes can't be named without its package."""
    return isinstance(e, OSError) or type(e).__module__.startswith("google.auth")


def ask(call, what: str) -> dict:
    """Make a call that changes nothing public, and read its answer."""
    try:
        return check(call(), what)
    except Exception as e:
        if not is_connection_error(e):
            raise
        raise PlayError("%s got no answer from Google (%s). Try again later."
                        % (what, type(e).__name__)) from e


class Edit:
    """An open edit. Use it through `opened`, which always closes it."""

    def __init__(self, http, package: str) -> None:
        self.http, self.package, self.committed = http, package, False
        self.id = ask(lambda: http.post("%s/%s/edits" % (API, package)), "edits.insert")["id"]
        self.url = "%s/%s/edits/%s" % (API, package, self.id)
        self.upload_url = "%s/%s/edits/%s" % (UPLOAD, package, self.id)

    def get(self, path: str, what: str) -> dict:
        return ask(lambda: self.http.get(self.url + path), what)

    def put(self, path: str, body: dict, what: str) -> dict:
        return ask(lambda: self.http.put(
            self.url + path, data=json.dumps(body),
            headers={"Content-Type": "application/json; charset=utf-8"}), what)

    def delete(self, path: str, what: str) -> dict:
        return ask(lambda: self.http.delete(self.url + path), what)

    def upload(self, path: str, data: bytes, mime: str, what: str) -> dict:
        return ask(lambda: self.http.post(self.upload_url + path + "?uploadType=media", data=data,
                                          headers={"Content-Type": mime}), what)

    def validate(self) -> None:
        ask(lambda: self.http.post(self.url + ":validate"), "edits.validate")

    def commit(self, in_review: str = "refuse", not_sent_for_review: bool = False) -> None:
        params = {"changesInReviewBehavior": IN_REVIEW[in_review]}
        if not_sent_for_review:
            params["changesNotSentForReview"] = "true"
        try:
            resp = self.http.post(self.url + ":commit", params=params)
            why = "answer %s" % resp.status_code if resp.status_code >= 500 else ""
        except OSError as e:  # requests' own errors are OSErrors
            resp, why = None, type(e).__name__
        except Exception as e:
            if not is_connection_error(e):
                raise
            # The sign-in failed. That comes before the call, or after a "no" to it.
            raise PlayError("edits.commit was not sent, the sign-in failed (%s). Try again later."
                            % type(e).__name__) from e
        if why:
            lost = PlayError("edits.commit got no clear answer (%s), so it may have arrived or "
                             "not. Run a report before anything is sent again." % why)
            lost.unsure = True
            raise lost
        if not resp.ok:
            check(resp, "edits.commit")
        self.committed = True


@contextlib.contextmanager
def opened(http, package: str):
    """An edit that is deleted at the end, whatever happens, unless committed."""
    edit = Edit(http, package)
    try:
        yield edit
    finally:
        if not edit.committed:
            # It is thrown away. A failure here must not hide the real one, and
            # an edit nobody commits changes nothing and expires by itself.
            try:
                gone = http.delete(edit.url)
                if not gone.ok:
                    print("note: the unused edit could not be deleted [%s]; it expires by itself"
                          % gone.status_code, file=sys.stderr)
            except Exception as e:  # noqa: BLE001
                print("note: the unused edit could not be deleted (%s); it expires by itself"
                      % type(e).__name__, file=sys.stderr)
