//
//  ExerciseActivityBarView.swift
//  xdrip
//
//  A local, non-clinical status control for a user-recorded active exercise.
//  It never changes glucose alerts, insulin logic, or treatment data.
//

import UIKit

final class ExerciseActivityBarView: UIView {
    enum Placement {
        case top, bottom
    }

    var onEnd: (() -> Void)?
    var onPlacementChange: ((Placement) -> Void)?

    private let statusLabel = UILabel()
    private let statusIcon = UIImageView()
    private let endButton = UIButton(type: .system)
    private var currentPlacement: Placement = .bottom
    private var dragStartY: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    func update(exercise: AttentionContextEvent) {
        backgroundColor = .systemOrange
        statusIcon.image = UIImage(systemName: "circle.fill")
        statusIcon.tintColor = UIColor.black.withAlphaComponent(0.7)
        endButton.isHidden = false
        isUserInteractionEnabled = true
        let elapsed = max(0, Int(Date().timeIntervalSince(exercise.occurredAt)))
        let minutes = elapsed / 60
        let seconds = elapsed % 60
        let duration = minutes < 60
            ? "\(minutes)m \(seconds)s"
            : "\(minutes / 60)h \(minutes % 60)m \(seconds)s"
        statusLabel.text = "Exercise active · \(duration)"
    }

    func showLoggedCompletion() {
        backgroundColor = .systemGreen
        statusIcon.image = UIImage(systemName: "checkmark.circle.fill")
        statusIcon.tintColor = .black
        statusLabel.text = "Exercise logged"
        endButton.isHidden = true
        isUserInteractionEnabled = false
        accessibilityLabel = "Exercise logged"
    }

    private func setup() {
        backgroundColor = .systemOrange
        layer.cornerRadius = 18
        layer.cornerCurve = .continuous
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.28
        layer.shadowRadius = 10
        layer.shadowOffset = CGSize(width: 0, height: 4)
        accessibilityIdentifier = "activeExerciseBar"

        statusIcon.contentMode = .scaleAspectFit
        statusIcon.translatesAutoresizingMaskIntoConstraints = false
        statusIcon.widthAnchor.constraint(equalToConstant: 18).isActive = true
        statusIcon.heightAnchor.constraint(equalToConstant: 18).isActive = true

        statusLabel.font = .preferredFont(forTextStyle: .headline)
        statusLabel.textColor = .black
        statusLabel.adjustsFontForContentSizeCategory = true
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        var endConfiguration = UIButton.Configuration.filled()
        endConfiguration.title = "End"
        endConfiguration.baseForegroundColor = .black
        endConfiguration.baseBackgroundColor = .white
        endConfiguration.cornerStyle = .capsule
        endConfiguration.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 15, bottom: 8, trailing: 15)
        endButton.configuration = endConfiguration
        endButton.titleLabel?.font = .preferredFont(forTextStyle: .headline)
        endButton.addTarget(self, action: #selector(endTapped), for: .touchUpInside)
        endButton.accessibilityLabel = "End exercise"

        let stack = UIStackView(arrangedSubviews: [statusIcon, statusLabel, UIView(), endButton])
        stack.alignment = .center
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 58),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:))))
    }

    @objc private func endTapped() {
        onEnd?()
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        switch gesture.state {
        case .began:
            dragStartY = center.y
        case .ended, .cancelled:
            let verticalDistance = gesture.translation(in: superview).y
            guard abs(verticalDistance) > 32 else { return }
            let placement: Placement = verticalDistance < 0 ? .top : .bottom
            guard placement != currentPlacement else { return }
            currentPlacement = placement
            onPlacementChange?(placement)
        default:
            break
        }
    }
}
