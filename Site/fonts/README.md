# Self-hosted fonts

The site loads **no external resources** — the CSP in `../_headers` sets `font-src 'self'`,
so the design-system fonts live here:

| File | Family | Where to get it |
| --- | --- | --- |
| `Fraunces.woff2` | Fraunces (variable, wght 600 used) | [Google Fonts](https://fonts.google.com/specimen/Fraunces) |
| `DMSerifDisplay-Regular.woff2` | DM Serif Display | [Google Fonts](https://fonts.google.com/specimen/DM+Serif+Display) |
| `InstrumentSerif-Regular.woff2` | Instrument Serif | [Google Fonts](https://fonts.google.com/specimen/Instrument+Serif) |
| `InstrumentSerif-Italic.woff2` | Instrument Serif Italic | same |
| `DMSans.woff2` | DM Sans (variable, wght 400–500 used) | [Google Fonts](https://fonts.google.com/specimen/DM+Sans) |
| `PlayfairDisplay-Italic.woff2` | Playfair Display Italic (wordmark only) | [Google Fonts](https://fonts.google.com/specimen/Playfair+Display) |

## Licenses

All five families are under the SIL Open Font License 1.1. The site may serve them only if each
family's copyright notice and license sit beside its files, so add a family's license file to this
folder in the same commit as its `.woff2`. Copy the first four from
[`FernletKit/Sources/FernletUI/Resources/Fonts/LICENSES/`](../../FernletKit/Sources/FernletUI/Resources/Fonts/LICENSES). The app doesn't bundle Playfair
Display, so its license is the `OFL.txt` from Google Fonts' Playfair Display, saved as
`PlayfairDisplay-OFL.txt`.

| Font files | License file |
| --- | --- |
| `Fraunces.woff2` | `Fraunces-OFL.txt` |
| `DMSerifDisplay-Regular.woff2` | `DMSerifDisplay-OFL.txt` |
| `InstrumentSerif-Regular.woff2`, `InstrumentSerif-Italic.woff2` | `InstrumentSerif-OFL.txt` |
| `DMSans.woff2` | `DMSans-OFL.txt` |
| `PlayfairDisplay-Italic.woff2` | `PlayfairDisplay-OFL.txt` |

The Pages workflow will not deploy a `.woff2` in this folder without its license file.

## Making the `.woff2` files

Download the family from Google Fonts and convert the unmodified TTF with
[`woff2_compress`](https://github.com/google/woff2), which only compresses. For the three families
`style.css` loads as `woff2-variations`, convert the variable font: `Fraunces[SOFT,WONK,opsz,wght].ttf`,
`DMSans[opsz,wght].ttf` and `PlayfairDisplay-Italic[wght].ttf`.

Don't subset, instance or otherwise edit a font on the way. The OFL counts any of that as a
Modified Version (OFL FAQ 2.2 and 2.6), and Playfair Display reserves its name, so a modified copy
could not be served as "Playfair Display". Two shortcuts produce modified files, so avoid both:

- saving the `.woff2` files that `fonts.googleapis.com/css2?...` returns, which are subsets;
- converting the app's bundled Fraunces or DM Sans TTFs, which are static instances made from
  the variable fonts.

## Where these copies came from

Converted on 2026-12-24 with `woff2_compress` 1.0.3 from unmodified TTFs. Fraunces, DM Sans and
Playfair Display came from [google/fonts](https://github.com/google/fonts) at commit `ba5b6e57`.
DM Serif Display and Instrument Serif came from the app's bundled TTFs, which are identical to the
files at that commit.

`style.css` gives each `@font-face` a fallback stack, so a page still reads correctly in system
serifs and sans-serifs while a font loads or if one is missing.
