//
//  QuranInteractor+Teach.swift
//  QuranEngine
//

import AudioBannerFeature
import Combine
import QuranKit
import UIKit

extension QuranInteractor {
    // MARK: Ways in

    var isTeachOn: Bool {
        deps.teach?.isOn() ?? false
    }

    /// The More menu's Learn with the teacher: the Mushaf of a print voice follow suits, with no Memorise running.
    var isTeachFromPageAvailable: Bool {
        isTeachOn && quranMode == .arabic && isVoiceFollowAvailable && memoriseReader == nil
    }

    /// The ayah menu's Learn from here: Memorise may run, and the host asks to stop it first.
    var isTeachFromHereAvailable: Bool {
        isTeachOn && quranMode == .arabic
    }

    func onTeachTapped() {
        guard let ayah = visiblePages.min()?.firstVerse ?? contentViewModel?.visiblePages.first?.firstVerse else {
            return
        }
        presenter?.dismissPresentedViewController { [weak self] in
            self?.deps.teach?.learnFromPage(ayah)
        }
    }

    func learnFromHere(_ verses: [AyahNumber]) {
        guard let ayah = verses.first else {
            return
        }
        contentViewModel?.removeAyahMenuHighlight()
        presenter?.dismissPresentedViewController { [weak self] in
            self?.deps.teach?.learnFromHere(ayah)
        }
    }

    /// Back while a lesson runs ends it and stays in the reader.
    func teachUsesBack() -> Bool {
        deps.teach?.backTapped() ?? false
    }

    // MARK: Reader on screen

    var isReaderOnScreen: Bool {
        readerAppeared && appIsActive
    }

    func readerAppearanceChanged(_ appeared: Bool) {
        let before = isReaderOnScreen
        readerAppeared = appeared
        hostLink?.changed()
        notifyOnScreenChanged(from: before)
    }

    // MARK: Audio bar hooks

    /// The audio bar is built again whenever the content loads, so the hooks go on each new one.
    func applyTeachHooks(to viewModel: AudioBannerViewModel) {
        guard let teach = deps.teach else {
            return
        }
        viewModel.swallowsBannerPlay = { teach.playPressed() }
        viewModel.onReaderPlayback = { teach.readerPlayed() }
        viewModel.displayedReciterName = teachTeacherName
    }

    // MARK: Attaching

    /// Hands the host the reader once its pages and bars are here; the content can load again, which keeps it.
    func attachTeachIfNeeded() {
        guard let teach = deps.teach, !hasTeach else {
            return
        }
        hasTeach = true
        appIsActive = UIApplication.shared.applicationState == .active
        observeAppActivity()
        let reader = QuranTeachReader(
            quran: deps.quran,
            reading: readingPreferences.reading,
            isTranslationShowing: { [weak self] in self?.quranMode == .translation },
            isOnScreen: { [weak self] in self?.isReaderOnScreen ?? false },
            presenter: { [weak self] in self?.presenter },
            show: { [weak self] ayah in
                guard let self, !visiblePages.contains(ayah.page) else {
                    return
                }
                contentViewModel?.navigate(to: ayah.page)
            },
            highlight: { [weak self] from, to in self?.contentViewModel?.highlightLessonPiece(from: from, to: to) },
            frame: { [weak self] from, to in self?.contentViewModel?.frame(ofAyahsFrom: from, to: to) },
            play: { [weak self] path, from, to, times, allowingDownload, events in
                self?.audioBanner?.playForTeacher(
                    reciterPath: path, from: from, to: to, times: times, allowingDownload: allowingDownload, events: events
                ) ?? false
            },
            pause: { [weak self] in self?.audioBanner?.pauseRecitation() },
            resume: { [weak self] in self?.audioBanner?.resumeRecitation() },
            stop: { [weak self] in self?.audioBanner?.stopHostPlayback() },
            span: { [weak self] path, sura, from, to in
                await self?.audioBanner?.teacherSpanMilliseconds(reciterPath: path, sura: sura, from: from, to: to) ?? 0
            },
            joined: { [weak self] path, sura in
                await self?.audioBanner?.teacherJoinedAyahs(reciterPath: path, sura: sura) ?? []
            },
            download: { [weak self] path, sura in self?.audioBanner?.teacherDownloadURL(reciterPath: path, sura: sura) },
            setBar: { [weak self] in self?.presenter?.presentTeachBar($0, atTop: $1) },
            showTeacher: { [weak self] name in
                self?.teachTeacherName = name
                self?.audioBanner?.displayedReciterName = name
            }
        )
        teachReader = reader
        teach.attach(reader)
    }

    /// Closed, or replaced by another reader: the host lets this one go, once.
    func leaveTeach() {
        guard let teach = deps.teach, teachReader != nil else {
            return
        }
        teachReader = nil
        teachCancellables.removeAll()
        teach.readerLeaving()
    }

    // MARK: Private

    private func observeAppActivity() {
        let center = NotificationCenter.default
        center.publisher(for: UIApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in self?.appActivityChanged(true) }
            .store(in: &teachCancellables)
        center.publisher(for: UIApplication.willResignActiveNotification)
            .sink { [weak self] _ in self?.appActivityChanged(false) }
            .store(in: &teachCancellables)
    }

    private func appActivityChanged(_ active: Bool) {
        let before = isReaderOnScreen
        appIsActive = active
        notifyOnScreenChanged(from: before)
    }

    private func notifyOnScreenChanged(from before: Bool) {
        let now = isReaderOnScreen
        if now != before {
            teachReader?.onScreenChanged(now)
        }
    }
}
