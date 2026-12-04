//
//  QuranViewController+Memorise.swift
//  QuranEngine
//

import UIKit

extension QuranViewController {
    func presentMemoriseBar(_ viewController: UIViewController?) {
        guard let quranView = view as? QuranView else {
            return
        }
        if let old = children.first(where: { $0.viewIfLoaded != nil && $0.viewIfLoaded === quranView.memoriseBarView }) {
            old.willMove(toParent: nil)
            quranView.setMemoriseBarView(nil)
            old.removeFromParent()
        }
        guard let viewController else {
            return
        }
        addChild(viewController)
        quranView.setMemoriseBarView(viewController.view)
        viewController.didMove(toParent: self)
    }

    func closeReader() {
        navigationController?.popViewController(animated: true)
    }
}
