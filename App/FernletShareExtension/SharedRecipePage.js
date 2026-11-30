// SharedRecipePage.js
// FernletShareExtension
//
// Safari runs this file inside the page being shared, before the share extension opens
// (NSExtensionJavaScriptPreprocessingFile in Info.plist). It hands the extension what Safari has
// already loaded, so nothing has to be fetched again: the page's address and title, its
// schema.org JSON-LD blocks, its visible text, and its main picture's address.
//
// It only reads the page. It changes nothing, sends nothing anywhere, and makes no request.
//
// The limits below are the inbox's limits (SharedRecipeInboxWriter.swift, and the app side's
// SharedRecipeInbox.swift); FernletTests/SharedRecipeInboxMirrorTests holds the numbers together.
// The extension applies them again to whatever arrives. Plain ES5 on purpose.

var SharedRecipePage = function () {};

SharedRecipePage.prototype = {
    // Most JSON-LD blocks taken from one page.
    maxJSONLDBlocks: 32,
    // Longest single JSON-LD block taken; a longer one is skipped.
    maxJSONLDBlockCharacters: 262144,
    // Most JSON-LD characters taken across all blocks; reading stops before passing it.
    maxJSONLDCharacters: 524288,
    // Most characters of the page's visible text taken.
    maxPageTextCharacters: 60000,

    // The text of each JSON-LD script block, within the limits above.
    readJSONLD: function () {
        var blocks = [];
        var total = 0;
        var scripts = document.querySelectorAll('script[type="application/ld+json"]');
        var count = Math.min(scripts.length, this.maxJSONLDBlocks);
        for (var index = 0; index < count; index += 1) {
            var text = scripts[index].textContent || "";
            if (text.length === 0 || text.length > this.maxJSONLDBlockCharacters) {
                continue;
            }
            if (total + text.length > this.maxJSONLDCharacters) {
                break;
            }
            blocks.push(text);
            total += text.length;
        }
        return blocks;
    },

    // The page's visible text, cut to the limit; an empty string when the page has no body.
    readPageText: function () {
        if (!document.body) {
            return "";
        }
        return String(document.body.innerText || "").substring(0, this.maxPageTextCharacters);
    },

    // The page's main picture address (og:image), or an empty string.
    readPageImage: function () {
        var meta = document.querySelector('meta[property="og:image"]');
        return meta ? String(meta.getAttribute("content") || "") : "";
    },

    // Called by Safari. A page error still returns at least the address.
    run: function (parameters) {
        var result = { url: "", title: "", jsonLD: [], pageText: "", pageImage: "" };
        try {
            result.url = String(document.URL || "");
            result.title = String(document.title || "");
            result.jsonLD = this.readJSONLD();
            result.pageText = this.readPageText();
            result.pageImage = this.readPageImage();
        } catch (error) {
            // Keep whatever was read before the error; the extension handles missing fields.
        }
        parameters.completionFunction(result);
    },

    // Called by Safari after the extension finishes. Nothing to do: the page is never changed.
    finalize: function (parameters) {}
};

var ExtensionPreprocessingJS = new SharedRecipePage();
