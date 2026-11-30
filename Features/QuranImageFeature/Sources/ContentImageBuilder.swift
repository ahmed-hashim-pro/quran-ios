//
//  ContentImageBuilder.swift
//  Quran
//
//  Created by Afifi, Mohamed on 9/16/19.
//  Copyright © 2019 Quran.com. All rights reserved.
//

import AnnotationsService
import AppDependencies
import Foundation
import ImageService
import QuranKit
import QuranPagesFeature
import ReadingService
import SwiftUI
import UIKit
import Utilities
import VLogging

@MainActor
public struct ContentImageBuilder {
    // MARK: Lifecycle

    public init(container: AppDependencies, overlayService: VerseOverlayService) {
        self.container = container
        self.overlayService = overlayService
    }

    // MARK: Public

    #if QURAN_SYNC
    @ViewBuilder
    public func build(
        at page: Page,
        onAyahReadingBookmarkTap: @escaping (AyahNumber, CGPoint) -> Void,
        onPageReadingBookmarkTap: @escaping (CGRect) -> Void
    ) -> some View {
        let reading = ReadingPreferences.shared.reading
        if reading.usesLinePages {
            let linePageAssetService = Self.buildLinePageAssetService(reading: reading, container: container)
            let viewModel = ContentLineViewModel(
                reading: reading,
                page: page,
                linePageAssetService: linePageAssetService,
                overlayService: overlayService
            )
            ContentLineView(
                viewModel: viewModel,
                onAyahReadingBookmarkTap: onAyahReadingBookmarkTap,
                onPageReadingBookmarkTap: onPageReadingBookmarkTap
            )
        } else {
            let imageService = Self.buildImageDataService(reading: reading, container: container)
            let viewModel = ContentImageViewModel(
                reading: reading,
                page: page,
                imageDataService: imageService,
                overlayService: overlayService
            )
            ContentImageView(
                viewModel: viewModel,
                onAyahReadingBookmarkTap: onAyahReadingBookmarkTap,
                onPageReadingBookmarkTap: onPageReadingBookmarkTap
            )
        }
    }

    #else
    @ViewBuilder
    public func build(at page: Page) -> some View {
        let reading = ReadingPreferences.shared.reading
        if reading.usesLinePages {
            let linePageAssetService = Self.buildLinePageAssetService(reading: reading, container: container)
            let viewModel = ContentLineViewModel(
                reading: reading,
                page: page,
                linePageAssetService: linePageAssetService,
                overlayService: overlayService
            )
            ContentLineView(viewModel: viewModel)
        } else {
            let imageService = Self.buildImageDataService(reading: reading, container: container)
            let viewModel = ContentImageViewModel(
                reading: reading,
                page: page,
                imageDataService: imageService,
                overlayService: overlayService
            )
            ContentImageView(viewModel: viewModel)
        }
    }

    #endif

    /// Glyphs on each page of the print being read, keyed by page number, or nil where the print has no glyph
    /// table (line pages) or its files are missing.
    public func glyphCountsPerPage() async -> [Int: Int]? {
        let reading = ReadingPreferences.shared.reading
        guard let service = glyphService(reading) else {
            return nil
        }
        do {
            return try await service.glyphCountsPerPage()
        } catch {
            logger.error("Images: couldn't count glyphs per page for \(reading): \(error)")
            return nil
        }
    }

    /// Every ayah's glyphs on each page of the print being read, or nil where the print has no glyph table.
    public func pageRows() async -> [(page: Int, sura: Int, ayah: Int, glyphs: Int)]? {
        let reading = ReadingPreferences.shared.reading
        guard let service = glyphService(reading) else {
            return nil
        }
        do {
            return try await service.pageRows()
        } catch {
            logger.error("Images: couldn't read the page rows of \(reading): \(error)")
            return nil
        }
    }

    // MARK: Internal

    static func buildImageDataService(reading: Reading, container: AppDependencies) -> ImageDataService {
        let readingDirectory = Self.readingDirectory(reading, container: container)
        return ImageDataService(
            ayahInfoDatabase: reading.ayahInfoDatabase(in: readingDirectory),
            imagesURL: reading.imagesDirectory(in: readingDirectory),
            ayahMarkerURL: container.remoteResources?.resource(for: reading)?.ayahMarkerURL
        )
    }

    static func buildLinePageAssetService(reading: Reading, container: AppDependencies) -> LinePageAssetService {
        guard let metrics = reading.linePageMetrics else {
            preconditionFailure("Attempted to build line-page assets for non-line-page reading \(reading)")
        }
        return LinePageAssetService(
            readingDirectory: Self.readingDirectory(reading, container: container),
            metrics: metrics,
            quran: reading.quran,
            ayahMarkerURL: container.remoteResources?.resource(for: reading)?.ayahMarkerURL
        )
    }

    static func readingDirectory(_ reading: Reading, container: AppDependencies) -> URL {
        let remoteResource = container.remoteResources?.resource(for: reading)
        let remotePath = remoteResource?.downloadDestination.url
        let bundlePath = { Bundle.main.url(forResource: reading.localPath, withExtension: nil) }
        logger.info("Images: Use \(remoteResource != nil ? "remote" : "bundle") For reading \(reading)")
        return remotePath ?? bundlePath()!
    }

    // MARK: Private

    private let container: AppDependencies
    private let overlayService: VerseOverlayService

    private func glyphService(_ reading: Reading) -> ImageDataService? {
        guard !reading.usesLinePages else {
            return nil
        }
        let remoteDirectory = container.remoteResources?.resource(for: reading)?.downloadDestination.url
        guard let directory = remoteDirectory ?? Bundle.main.url(forResource: reading.localPath, withExtension: nil) else {
            return nil
        }
        let database = reading.ayahInfoDatabase(in: directory)
        guard FileManager.default.fileExists(atPath: database.path) else {
            return nil
        }
        return ImageDataService(ayahInfoDatabase: database, imagesURL: reading.imagesDirectory(in: directory), ayahMarkerURL: nil)
    }
}

private extension Reading {
    // TODO: Add cropInsets back
    var cropInsets: UIEdgeInsets {
        switch self {
        case .hafs_1405:
            return .zero // UIEdgeInsets(top: 10, left: 34, bottom: 40, right: 24)
        case .hafs_1421:
            return .zero
        case .hafs_1440:
            return .zero
        case .hafs_1439:
            return .zero
        case .hafs_1441:
            return .zero
        case .tajweed:
            return .zero
        case .indoPak:
            return .zero
        case .madinaColored, .newMadani, .naskh, .shemerly, .qaloon, .warsh:
            return .zero
        }
    }
}
