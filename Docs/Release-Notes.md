# Release notes

What each release must tell the people who use Fernlet. [Release-Process.md](Release-Process.md) §4
requires the notes to call out any change to the egress allowlist, the privacy policy, key custody or an
at-rest format: those are the changes users are being asked to trust. A change of that kind adds its
lines here, under "Next release", in the same pull request that makes it. At release, the section is
copied into the GitHub Release and a new one is started.

This file was started on 2026-12-01. Changes of those four kinds that landed between the last tagged
release and that day are not listed here yet; they are in the change notes at the top of
[Privacy-Policy.md](Privacy-Policy.md) and in [No-Tracking-Wall.md](No-Tracking-Wall.md), and need
gathering before the next release is published.

## Next release (not yet tagged)

### Changes you are being asked to trust

**Fernlet now reads a post you share from Instagram or TikTok.**

- *What changed.* When you share a post from Instagram or TikTok to Fernlet and the share does not
  already include the recipe, Fernlet asks that site for the post, once, while you look at the review,
  and reads its caption. If the recipe is not there, it may read a link in the caption to the creator's
  own website, fetch the post's pictures (read on your phone, then discarded), or, for a TikTok video,
  fetch the text of what is said in it. Until now Fernlet never contacted either site.
- *Egress allowlist.* One host is added to the list of hosts Fernlet itself chooses to contact:
  `www.instagram.com`, for a shared photo post's embed page, which names the post's pictures. The
  shared post's own address is yours and is asked for as you shared it, with everything after the `?`
  removed. `RecipePostClient.swift` joins the files allowed to make a request, and it is the only one
  that asks Instagram or TikTok for anything. See [No-Tracking-Wall.md](No-Tracking-Wall.md) §3 and §4b.
- *What the site sees.* Your internet address and which public post was asked for, as it would if you
  opened the link in a browser. No cookies, no login, no referrer, nothing that identifies you, and
  nothing in the background. The requests carry an iPhone Safari client name, so they do not say they
  come from Fernlet.
- *Limits.* At most 40 posts a day from each site. If a site refuses a request, Fernlet shows "paste the
  caption or pick a screenshot", does not try again, and asks that site for nothing for an hour.
  Comments are never read and the video is never fetched.
- *The sites' terms.* Instagram's terms of use (4.2) and TikTok's (3.4) forbid collecting from them by
  automated means. Fernlet reads only a post you share, one at a time, and this is stated plainly in
  [No-Tracking-Wall.md](No-Tracking-Wall.md) §6.
- *Privacy policy.* Section 7 gains the paragraph "Reading a post you share from Instagram or TikTok".
  The policy's effective date is now December 1, 2026.
- *Kept on your iPhone.* A count of posts asked for today from each site, and when a pause after a
  refusal ends. Nothing about which posts. "Delete everything" removes it.

### Also in this release

- A recipe that is read without a name is asked for one before the editor opens.
- A TikTok or Instagram link pasted into Import recipe is no longer fetched under Fernlet's own name; share
  the post to Fernlet instead.
