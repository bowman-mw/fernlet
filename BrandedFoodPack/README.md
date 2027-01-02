# The branded food pack

The full branded food catalog (364,457 USDA branded products with UPC/GTIN barcodes) is not part of the
app install. It is an **Apple-hosted asset pack** (Background Assets): the App Store hosts it, and iOS
downloads and unpacks it on the phone. `BrandedCatalogResourceLoader` attaches it to the live
`FoodCatalog` as a second source. Without it the app uses the bundled base catalog
(`FernletKit/Sources/FoodCatalog/Resources/FoodCatalog.sqlite`: generics and 109,163 branded rows).

It replaced On-Demand Resources on 2026-12-12: iOS 27 deprecates them, and from early 2027 App Store
Connect refuses them from apps new to them. Unlike them, iOS never clears a pack by itself.

| File | What |
|---|---|
| `Manifest.json` | The pack: its id (`branded-foods`), when it downloads, and the file it holds. |
| `Foods/BrandedFoods-v2.sqlite` | The database, 66 MB. Gitignored, built by the script below. |
| `branded-foods.aar` | The pack to upload, 36 MB. Gitignored, built by the script below. |

```sh
Scripts/branded-catalog/make-pack.sh
```

downloads the published database (GitHub Release `branded-food-catalog-v1`, public-domain USDA data, hash
pinned in the script), rewrites it in the compact layout with slim rows
(`Scripts/food-catalog/compact_catalog.py --slim`, which compares every row with the source) and packages it. **No build of the app needs either file**:
not Debug, not Release, not Xcode Cloud. They are needed to upload the pack, and for the tests and probes
that read the real database.

## How the app is wired
- `App/Fernlet/BrandedFoodPack.swift`: `AppleHostedFoodPack`, the one file that talks to
  `AssetPackManager` for this pack (the workout pack has its own, `WorkoutPack/README.md`). It opens nothing itself; the file is opened read-only with `immutable=1`
  (`CatalogDatabaseFile`), and its URL is asked for again each time.
- `App/FernletFoodDownloader`: the downloader extension Apple requires (`StoreDownloaderExtension`), shared by
  both packs. It decides nothing and takes Apple's behaviour as it is.
- `App/Fernlet/Info.plist`: `BAAppGroupID` (`group.MBO.Fernlet`, shared with the extension),
  `BAHasManagedAssetPacks`, `BAUsesAppleHosting`.

## Versions
Every installed version of the app is served the same live pack, and a new pack can arrive while the app
has the old database open. So:
- A published database never changes. A new one gets a **new file name** (`BrandedFoods-v3.sqlite`),
  set in `Manifest.json`, `make-pack.sh` and `AppleHostedFoodPack.databasePath` in one commit.
- The new pack **keeps the old file** while app versions that ask for it are still in use.
- Measured in the simulator (iOS 27.2, 2026-12-13): a new pack version holding the same file name arrived
  while the database was open, and the open one went on answering. A pack removed under an open database
  fails every read of it. So `BrandedCatalogResourceLoader` closes it before removing a pack, and checks on
  every return to the app that the list still answers.
- `BrandedFoods-v1.sqlite` (122 MB on the phone) held the same foods as plain compact rows. v2 (2027-01-01) stores
  them slim behind a view named `food`, which the same reader reads: 66 MB. The pack carries v2 only
  (owner, 2027-01-01): a build that still asks for v1 uses the base catalog until it is updated.
- A build that finds no file under its name, or a layout it does not know (`FoodCatalogLayout`), has no
  pack and uses the base catalog.

## Upload
In App Store Connect the pack is uploaded separately from the app (Transporter, or the App Store Connect
API), then used for internal TestFlight testing, and sent to review when it goes to external testers or
the App Store. The app's identifier must first have the `group.MBO.Fernlet` app group on the extension's
identifier `MBO.Fernlet.FoodDownloader`, which Xcode's automatic signing registers.

## Trying a pack without App Store Connect
`xcrun ba-serve` serves a pack to a simulator or a phone; the phone is pointed at it in Settings >
Developer > Development Overrides. With no server and no App Store, the app logs
`brandedCatalog.pack.unavailable` and stays on the base catalog.

## Regeneration
From the USDA FDC branded download with the scripts under `Scripts/branded-catalog/` (see that folder).
