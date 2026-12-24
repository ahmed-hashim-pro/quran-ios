/// The ayah menu's actions for a host that draws its own buttons. An action the menu would leave out does nothing.
@MainActor
public final class AyahMenuActions {
    // MARK: Lifecycle

    init(viewModel: AyahMenuViewModel) {
        self.viewModel = viewModel
    }

    // MARK: Public

    public var canTag: Bool { viewModel.canTag }
    public var canCopy: Bool { viewModel.canShareText }
    public var canShareText: Bool { viewModel.canShareText }
    public var canShareImage: Bool { viewModel.canShareCard }
    public var canShowTranslation: Bool { !viewModel.isTranslationView }

    public func play() {
        viewModel.play()
    }

    public func tag() {
        guard canTag else { return }
        viewModel.tag()
    }

    public func showTranslation() {
        guard canShowTranslation else { return }
        viewModel.showTranslation()
    }

    public func copy() async {
        guard canCopy else { return }
        await viewModel.copy()
    }

    public func shareText() async {
        guard canShareText else { return }
        await viewModel.share()
    }

    public func shareImage() async {
        guard canShareImage else { return }
        await viewModel.shareCard()
    }

    // MARK: Private

    private let viewModel: AyahMenuViewModel
}
