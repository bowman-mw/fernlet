import BackgroundAssets
import ExtensionFoundation
import StoreKit

/// The background downloader Apple requires of an app with Apple-hosted asset packs.
///
/// The system runs it to fetch and update the app's packs; which packs exist, and when each downloads,
/// is set by their manifests (`BrandedFoodPack/Manifest.json`, `WorkoutPack/Manifest.json`). It takes Apple's own behaviour whole:
/// it decides nothing, reads nothing of the person's and opens no connection of its own.
@main
struct FoodPackDownloader: StoreDownloaderExtension {}
