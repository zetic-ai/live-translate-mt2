import Foundation

enum ModelStorageMaintenance {
    private static let legacyCleanupVersion = 1
    private static let legacyCleanupKey = "modelStorageCleanupVersion"

    static func runBeforeLoadingModels() {
        removeLegacyTranslationModelsOnce()
        removeDuplicateLLMDownloads()
        removeStaleCompiledModelCopies()
    }

    private static func removeLegacyTranslationModelsOnce() {
        let defaults = UserDefaults.standard
        guard defaults.integer(forKey: legacyCleanupKey) < legacyCleanupVersion else {
            return
        }

        let fileManager = FileManager.default
        do {
            let applicationSupport = try fileManager.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            let artifacts = applicationSupport
                .appendingPathComponent("ZeticMLangeCache", isDirectory: true)
                .appendingPathComponent("artifacts", isDirectory: true)

            if let artifactFolders = try? fileManager.contentsOfDirectory(
                at: artifacts,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) {
                for artifactFolder in artifactFolders where containsTranslateGemma(
                    in: artifactFolder,
                    fileManager: fileManager
                ) {
                    try fileManager.removeItem(at: artifactFolder)
                }
            }

            defaults.set(legacyCleanupVersion, forKey: legacyCleanupKey)
        } catch {
            // Leave the migration pending so a later launch can retry.
            print("LiveTranslate: legacy model cleanup deferred: \(error.localizedDescription)")
        }
    }

    private static func containsTranslateGemma(
        in folder: URL,
        fileManager: FileManager
    ) -> Bool {
        guard let enumerator = fileManager.enumerator(
            at: folder,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return false
        }

        for case let fileURL as URL in enumerator {
            if fileURL.lastPathComponent.localizedCaseInsensitiveContains("translategemma") {
                return true
            }
        }
        return false
    }

    private static func removeStaleCompiledModelCopies() {
        let fileManager = FileManager.default

        if let cacheDirectory = try? fileManager.url(
            for: .cachesDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ) {
            removeIfPresent(
                cacheDirectory.appendingPathComponent(
                    "zetic_coreml_compiled",
                    isDirectory: true
                ),
                fileManager: fileManager
            )

            if let bundleIdentifier = Bundle.main.bundleIdentifier {
                removeIfPresent(
                    cacheDirectory
                        .appendingPathComponent(bundleIdentifier, isDirectory: true)
                        .appendingPathComponent(
                            "com.apple.e5rt.e5bundlecache",
                            isDirectory: true
                        ),
                    fileManager: fileManager
                )
            }
        }

        let temporaryDirectory = fileManager.temporaryDirectory
        guard let temporaryItems = try? fileManager.contentsOfDirectory(
            at: temporaryDirectory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        for item in temporaryItems
        where (
            item.lastPathComponent.hasPrefix("model_COREML_")
                && item.pathExtension == "mlmodelc"
        ) || (
            item.lastPathComponent.hasPrefix("CFNetworkDownload_")
                && item.pathExtension == "tmp"
        ) {
            removeIfPresent(item, fileManager: fileManager)
        }
    }

    private static func removeDuplicateLLMDownloads() {
        let fileManager = FileManager.default
        guard let applicationSupport = try? fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ) else {
            return
        }

        let artifacts = applicationSupport
            .appendingPathComponent("ZeticMLangeCache", isDirectory: true)
            .appendingPathComponent("artifacts", isDirectory: true)
        guard let enumerator = fileManager.enumerator(
            at: artifacts,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        var downloadsByName: [String: [URL]] = [:]
        for case let fileURL as URL in enumerator
        where fileURL.pathExtension == "ztc"
            && fileURL.deletingLastPathComponent().lastPathComponent
                .hasPrefix("llmTargetModel-") {
            downloadsByName[fileURL.lastPathComponent, default: []].append(fileURL)
        }

        for downloads in downloadsByName.values where downloads.count > 1 {
            let sorted = downloads.sorted {
                let left = try? $0.resourceValues(
                    forKeys: [.contentModificationDateKey]
                ).contentModificationDate
                let right = try? $1.resourceValues(
                    forKeys: [.contentModificationDateKey]
                ).contentModificationDate
                return (left ?? .distantPast) < (right ?? .distantPast)
            }
            for duplicate in sorted.dropFirst() {
                removeIfPresent(
                    duplicate.deletingLastPathComponent(),
                    fileManager: fileManager
                )
            }
        }
    }

    private static func removeIfPresent(_ url: URL, fileManager: FileManager) {
        guard fileManager.fileExists(atPath: url.path) else { return }
        do {
            try fileManager.removeItem(at: url)
        } catch {
            print(
                "LiveTranslate: cache cleanup skipped \(url.lastPathComponent): "
                    + error.localizedDescription
            )
        }
    }
}
