//
//  TwoLineNavigationTitleView.swift
//
//
//  Created by Mohamed Afifi on 2023-01-02.
//

import UIKit

public class TwoLineNavigationTitleView: UIView {
    // MARK: Lifecycle

    public init(firstLineFont: UIFont, secondLineFont: UIFont) {
        self.firstLineFont = firstLineFont
        self.secondLineFont = secondLineFont
        super.init(frame: .zero)
        setUp()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: Public

    public var firstLine: String = "" {
        didSet {
            firstLineAttributedText = nil
        }
    }

    public var firstLineAttributedText: NSAttributedString? {
        didSet { updateAttributedText() }
    }

    public var secondLine: String = "" {
        didSet { updateAttributedText() }
    }

    override public var intrinsicContentSize: CGSize {
        let first = firstLabel.intrinsicContentSize
        let second = secondLabel.intrinsicContentSize
        if isCompressed {
            return CGSize(width: first.width + lines.spacing + second.width, height: max(first.height, second.height))
        }
        return CGSize(width: max(first.width, second.width), height: first.height + second.height)
    }

    override public func layoutSubviews() {
        super.layoutSubviews()
        updateIsCompressed()
    }

    // MARK: Private

    private let firstLabel = UILabel()
    private let secondLabel = UILabel()
    private lazy var lines = UIStackView(arrangedSubviews: [firstLabel, secondLabel])

    private let firstLineFont: UIFont
    private let secondLineFont: UIFont

    private var isCompressed = false {
        didSet {
            guard oldValue != isCompressed else {
                return
            }
            lines.axis = isCompressed ? .horizontal : .vertical
            lines.spacing = isCompressed ? 8 : 0
            invalidateIntrinsicContentSize()
        }
    }

    private func setUp() {
        // A title still empty at the bar's first layout is otherwise held at zero size for good.
        translatesAutoresizingMaskIntoConstraints = false
        for label in [firstLabel, secondLabel] {
            label.textAlignment = .center
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.7
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        lines.axis = .vertical
        lines.alignment = .center
        addAutoLayoutSubview(lines)
        lines.vc.center()
        NSLayoutConstraint.activate([
            lines.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor),
        ])
    }

    private func updateIsCompressed() {
        if let containerHeight = navigationBar?.bounds.height {
            isCompressed = containerHeight < 34
        }
    }

    private func updateAttributedText() {
        firstLabel.attributedText = firstLineAttributedText
            ?? NSAttributedString(string: firstLine, attributes: [.font: firstLineFont])
        secondLabel.attributedText = NSAttributedString(string: secondLine, attributes: [.font: secondLineFont])
        // The bar keeps the room it measured for the last title until told.
        invalidateIntrinsicContentSize()
    }
}

private extension UIView {
    var navigationBar: UINavigationBar? {
        if let navigationBar = self as? UINavigationBar {
            return navigationBar
        } else {
            return superview?.navigationBar
        }
    }
}
