//
//  ReminderCell.swift
//  CoverMyMemory
//
//  Created by Kirill Maidanovich on 01.11.2026.
//

import UIKit

public final class ReminderCell: UITableViewCell {
    public static let reuseIdentifier = "ReminderCell"
    
    // MARK: - Callbacks
    public var onThumbnailTap: ((Data) -> Void)?
    public var onCheckmarkTap: (() -> Void)?
    
    // MARK: - UI Elements
    private let containerCardView: UIView = {
        let view = UIView()
        view.layer.cornerRadius = Constants.Radius.large
        view.layer.masksToBounds = true
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()
    
    private let avatarImageView: UIImageView = {
        let imageView = UIImageView()
        imageView.layer.cornerRadius = Constants.Radius.avatar
        imageView.layer.masksToBounds = true
        imageView.contentMode = .scaleAspectFill
        imageView.backgroundColor = .systemGray5
        imageView.translatesAutoresizingMaskIntoConstraints = false
        return imageView
    }()
    
    private let personNameLabel: UILabel = {
        let label = UILabel()
        label.font = .appSubheadline
        label.textColor = .appTextSecondary
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()
    
    private let timeLabel: UILabel = {
        let label = UILabel()
        label.font = .appCaption
        label.textColor = .appTextSecondary
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()
    
    private let titleLabel: UILabel = {
        let label = UILabel()
        label.font = .appCardTitle
        label.textColor = .appTextPrimary
        label.numberOfLines = 2
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()
    
    private let statusLabel: UILabel = {
        let label = UILabel()
        label.font = .appCaption
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()
    
    private let checkmarkButton: UIButton = {
        let button = UIButton(type: .custom)
        button.translatesAutoresizingMaskIntoConstraints = false
        return button
    }()
    
    private let thumbnailImageView: UIImageView = {
        let imageView = UIImageView()
        imageView.layer.cornerRadius = Constants.Radius.small
        imageView.layer.masksToBounds = true
        imageView.contentMode = .scaleAspectFill
        imageView.isUserInteractionEnabled = true
        imageView.isHidden = true
        imageView.translatesAutoresizingMaskIntoConstraints = false
        return imageView
    }()
    
    private var currentThumbnailData: Data?
    
    // MARK: - Constraints for Dynamic Content Width (Narrows when photo exists)
    private var contentTrailingToContainerConstraint: NSLayoutConstraint?
    private var contentTrailingToThumbnailConstraint: NSLayoutConstraint?
    
    // MARK: - Initialization
    public override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        backgroundColor = .clear
        contentView.backgroundColor = .clear
        setupViews()
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    // MARK: - Layout Configuration
    private func setupViews() {
        contentView.addSubview(containerCardView)
        
        containerCardView.addSubview(avatarImageView)
        containerCardView.addSubview(personNameLabel)
        containerCardView.addSubview(timeLabel)
        containerCardView.addSubview(titleLabel)
        containerCardView.addSubview(statusLabel)
        containerCardView.addSubview(checkmarkButton)
        containerCardView.addSubview(thumbnailImageView)
        
        let thumbTap = UITapGestureRecognizer(target: self, action: #selector(didTapThumbnail))
        thumbnailImageView.addGestureRecognizer(thumbTap)
        
        checkmarkButton.addTarget(self, action: #selector(didTapCheckmark), for: .touchUpInside)
        
        NSLayoutConstraint.activate([
            containerCardView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: Constants.Layout.cardGap / 2),
            containerCardView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: Constants.Layout.horizontalInset),
            containerCardView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -Constants.Layout.horizontalInset),
            containerCardView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -Constants.Layout.cardGap / 2),
            
            avatarImageView.topAnchor.constraint(equalTo: containerCardView.topAnchor, constant: Constants.Spacing.medium),
            avatarImageView.leadingAnchor.constraint(equalTo: containerCardView.leadingAnchor, constant: Constants.Spacing.medium),
            avatarImageView.widthAnchor.constraint(equalToConstant: Constants.Layout.avatarSize),
            avatarImageView.heightAnchor.constraint(equalToConstant: Constants.Layout.avatarSize),
            
            personNameLabel.topAnchor.constraint(equalTo: avatarImageView.topAnchor, constant: 2),
            personNameLabel.leadingAnchor.constraint(equalTo: avatarImageView.trailingAnchor, constant: Constants.Spacing.small),
            personNameLabel.trailingAnchor.constraint(lessThanOrEqualTo: checkmarkButton.leadingAnchor, constant: -Constants.Spacing.xSmall),
            
            timeLabel.topAnchor.constraint(equalTo: personNameLabel.bottomAnchor, constant: 2),
            timeLabel.leadingAnchor.constraint(equalTo: personNameLabel.leadingAnchor),
            timeLabel.trailingAnchor.constraint(lessThanOrEqualTo: checkmarkButton.leadingAnchor, constant: -Constants.Spacing.xSmall),
            
            checkmarkButton.topAnchor.constraint(equalTo: containerCardView.topAnchor, constant: Constants.Spacing.medium),
            checkmarkButton.trailingAnchor.constraint(equalTo: containerCardView.trailingAnchor, constant: -Constants.Spacing.medium),
            checkmarkButton.widthAnchor.constraint(equalToConstant: Constants.Layout.checkmarkButtonDimension),
            checkmarkButton.heightAnchor.constraint(equalToConstant: Constants.Layout.checkmarkButtonDimension),
            
            titleLabel.topAnchor.constraint(equalTo: avatarImageView.bottomAnchor, constant: Constants.Spacing.small),
            titleLabel.leadingAnchor.constraint(equalTo: avatarImageView.leadingAnchor),
            
            statusLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: Constants.Spacing.xSmall),
            statusLabel.leadingAnchor.constraint(equalTo: avatarImageView.leadingAnchor),
            statusLabel.bottomAnchor.constraint(equalTo: containerCardView.bottomAnchor, constant: -Constants.Spacing.medium),
            
            thumbnailImageView.trailingAnchor.constraint(equalTo: containerCardView.trailingAnchor, constant: -Constants.Spacing.medium),
            thumbnailImageView.bottomAnchor.constraint(equalTo: containerCardView.bottomAnchor, constant: -Constants.Spacing.medium),
            thumbnailImageView.widthAnchor.constraint(equalToConstant: Constants.Layout.thumbnailSize),
            thumbnailImageView.heightAnchor.constraint(equalToConstant: Constants.Layout.thumbnailSize)
        ])
        
        contentTrailingToContainerConstraint = titleLabel.trailingAnchor.constraint(equalTo: checkmarkButton.leadingAnchor, constant: -Constants.Spacing.small)
        contentTrailingToThumbnailConstraint = titleLabel.trailingAnchor.constraint(equalTo: thumbnailImageView.leadingAnchor, constant: -Constants.Spacing.small)
        
        contentTrailingToContainerConstraint?.isActive = true
    }
    
    // MARK: - State Configuration
    public func configure(with item: ReminderItem) {
        self.currentThumbnailData = item.photoThumbData
        
        titleLabel.text = item.title
        personNameLabel.text = item.personName.map { "For \($0)" } ?? "For You"
        
        if item.isLocationReminder {
            timeLabel.attributedText = makeLocationSubtitle(item.locationBadgeText ?? "Location reminder")
        } else if !item.isCompleted && item.isSnoozeActive {
            timeLabel.attributedText = makeSnoozingTimeSubtitle(item.timeFormatted ?? "All day")
        } else {
            timeLabel.attributedText = nil
            if let time = item.timeFormatted {
                timeLabel.text = time
            } else {
                timeLabel.text = "All day"
            }
        }
        
        if let thumbData = item.personThumbData, let image = UIImage(data: thumbData) {
            avatarImageView.image = image
        } else {
            avatarImageView.image = UIImage(systemName: AssetCatalog.Icons.person)
            avatarImageView.tintColor = .appAccent
        }
        
        if item.isCompleted {
            
            containerCardView.backgroundColor = .appCardCompleted
            checkmarkButton.isEnabled = true
            checkmarkButton.alpha = 1.0
            
            let checkConfig = UIImage.SymbolConfiguration(pointSize: 28, weight: .semibold)
            let checkImage = UIImage(systemName: AssetCatalog.Icons.checkmarkCircle, withConfiguration: checkConfig)?
                .withTintColor(.appCheckmarkGreen, renderingMode: .alwaysOriginal)
            checkmarkButton.setImage(checkImage, for: .normal)
            
            if item.hasPhoto, let photoData = item.photoThumbData, let thumb = UIImage(data: photoData) {
                thumbnailImageView.image = thumb
                thumbnailImageView.isHidden = false
                
                statusLabel.text = "Attached file 📎"
                statusLabel.textColor = .appTextGreen
                
                contentTrailingToContainerConstraint?.isActive = false
                contentTrailingToThumbnailConstraint?.isActive = true
            } else {
                thumbnailImageView.isHidden = true
                statusLabel.text = "Completed"
                statusLabel.textColor = .appTextGreen
                
                contentTrailingToThumbnailConstraint?.isActive = false
                contentTrailingToContainerConstraint?.isActive = true
            }
        } else {
            containerCardView.backgroundColor = item.isSnoozeActive ? .appCardSnoozing : .appCardBackground
            thumbnailImageView.isHidden = true
            
            checkmarkButton.isEnabled = item.canBeCompleted
            checkmarkButton.alpha = item.canBeCompleted ? 1.0 : 0.3
            
            let circleConfig = UIImage.SymbolConfiguration(pointSize: Constants.Layout.circleSymbolPointSize, weight: .regular)
            let circleImage = UIImage(systemName: AssetCatalog.Icons.circle, withConfiguration: circleConfig)?
                .withTintColor(UIColor.systemGray4, renderingMode: .alwaysOriginal)
            checkmarkButton.setImage(circleImage, for: .normal)
            
            if !item.canBeCompleted {
                statusLabel.text = item.deadlineText ?? "Scheduled"
            } else {
                statusLabel.text = item.deadlineText ?? "No deadline"
            }
            statusLabel.textColor = item.isSnoozeActive ? .appTextUrgent : .appTextSecondary
            
            contentTrailingToThumbnailConstraint?.isActive = false
            contentTrailingToContainerConstraint?.isActive = true
        }
    }
    
    @objc private func didTapCheckmark() {
        onCheckmarkTap?()
    }
    
    @objc private func didTapThumbnail() {
        if let data = currentThumbnailData {
            onThumbnailTap?(data)
        }
    }
    
    private func makeLocationSubtitle(_ locationText: String) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let config = UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
        if let pinImage = UIImage(systemName: AssetCatalog.Icons.mappinAndEllipse, withConfiguration: config)?
            .withTintColor(.appAccent, renderingMode: .alwaysOriginal) {
            let attachment = NSTextAttachment()
            attachment.image = pinImage
            attachment.bounds = CGRect(x: 0, y: -1.5, width: pinImage.size.width, height: pinImage.size.height)
            result.append(NSAttributedString(attachment: attachment))
            result.append(NSAttributedString(string: " "))
        }
        result.append(NSAttributedString(
            string: locationText,
            attributes: [
                .font: UIFont.appCaption,
                .foregroundColor: UIColor.appAccent
            ]
        ))
        return result
    }
    
    private func makeSnoozingTimeSubtitle(_ timeText: String) -> NSAttributedString {
        let result = NSMutableAttributedString(
            string: "\(timeText) ",
            attributes: [
                .font: UIFont.appCaption,
                .foregroundColor: UIColor.appTextUrgent
            ]
        )
        let config = UIImage.SymbolConfiguration(pointSize: 10.5, weight: .semibold)
        if let repeatIcon = UIImage(systemName: AssetCatalog.Icons.arrowClockwise, withConfiguration: config)?
            .withTintColor(.appTextUrgent, renderingMode: .alwaysOriginal) {
            let attachment = NSTextAttachment()
            attachment.image = repeatIcon
            attachment.bounds = CGRect(x: 0, y: -1.2, width: repeatIcon.size.width, height: repeatIcon.size.height)
            result.append(NSAttributedString(attachment: attachment))
        }
        return result
    }
}
