//
//  SettingsViewController.swift
//  FaceDataRecorder
//
//  Full settings screen for configuring capture sessions.
//  Presented modally from ViewController — no storyboard changes needed.
//
//  Sections:
//    1. Subject Info (ID, context)
//    2. Capture Mode (guided / freeform / dual sync)
//    3. Timing (FPS, record duration, prep countdown)
//    4. Emotion List (select built-in, add custom, per-emotion duration)
//

import UIKit

protocol SettingsDelegate: AnyObject {
    func settingsDidSave(_ config: SessionConfig)
}

class SettingsViewController: UITableViewController {

    weak var delegate: SettingsDelegate?
    var config: SessionConfig = .load()

    // MARK: - Section / Row Definitions

    private enum Section: Int, CaseIterable {
        case subject = 0
        case mode
        case timing
        case emotions
    }

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Session Settings"
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .cancel, target: self, action: #selector(cancelTapped))
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "Start", style: .done, target: self, action: #selector(startTapped))
        navigationItem.rightBarButtonItem?.tintColor = UIColor(red: 0.3, green: 0.8, blue: 0.65, alpha: 1)

        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        tableView.register(TextFieldCell.self, forCellReuseIdentifier: "textField")
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "emotionCell")
        tableView.keyboardDismissMode = .onDrag

        // Add "Add Custom Emotion" button at bottom of emotion section
        let footer = UIView(frame: CGRect(x: 0, y: 0, width: 0, height: 50))
        let addBtn = UIButton(type: .system)
        addBtn.setTitle("+ Add Custom Emotion", for: .normal)
        addBtn.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        addBtn.tintColor = UIColor(red: 0.3, green: 0.8, blue: 0.65, alpha: 1)
        addBtn.addTarget(self, action: #selector(addCustomEmotionTapped), for: .touchUpInside)
        addBtn.frame = footer.bounds
        addBtn.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        footer.addSubview(addBtn)
        tableView.tableFooterView = footer
    }

    // MARK: - Actions

    @objc private func cancelTapped() {
        dismiss(animated: true)
    }

    @objc private func startTapped() {
        config.save()
        delegate?.settingsDidSave(config)
        dismiss(animated: true)
    }

    @objc private func addCustomEmotionTapped() {
        let alert = UIAlertController(title: "Add Custom Emotion", message: nil, preferredStyle: .alert)
        alert.addTextField { $0.placeholder = "Emotion name (e.g., Curiosity)"; $0.autocapitalizationType = .words }
        alert.addTextField { $0.placeholder = "Duration (seconds, blank = default)"; $0.keyboardType = .decimalPad }
        alert.addAction(UIAlertAction(title: "Add", style: .default) { [weak self] _ in
            guard let self = self,
                  let name = alert.textFields?[0].text, !name.isEmpty else { return }
            let dur = alert.textFields?[1].text.flatMap { Double($0) }
            let item = EmotionItem(customName: name, duration: dur)
            // Avoid duplicates
            if !self.config.selectedEmotions.contains(where: { $0.name == item.name }) {
                self.config.selectedEmotions.append(item)
                self.tableView.reloadSections(IndexSet(integer: Section.emotions.rawValue), with: .automatic)
            }
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(alert, animated: true)
    }

    // MARK: - UITableViewDataSource

    override func numberOfSections(in tableView: UITableView) -> Int {
        return Section.allCases.count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch Section(rawValue: section)! {
        case .subject:  return "Subject Info"
        case .mode:     return "Capture Mode"
        case .timing:   return "Timing"
        case .emotions: return "Emotions (\(config.selectedEmotions.count) selected)"
        }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch Section(rawValue: section)! {
        case .subject:  return 3   // ID, context picker, context note
        case .mode:     return CaptureMode.allCases.count + 1  // modes + sync ID field
        case .timing:   return 3   // FPS, record duration, prep
        case .emotions: return config.selectedEmotions.count
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch Section(rawValue: indexPath.section)! {

        // ── Subject Info ──
        case .subject:
            if indexPath.row == 0 {
                let cell = tableView.dequeueReusableCell(withIdentifier: "textField", for: indexPath) as! TextFieldCell
                cell.configure(label: "Subject ID", value: config.subjectID, placeholder: "e.g., P001 or Baby_Emma") { [weak self] val in
                    self?.config.subjectID = val
                }
                return cell
            } else if indexPath.row == 1 {
                let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
                cell.textLabel?.text = "Context: \(config.context.displayName)"
                cell.accessoryType = .disclosureIndicator
                return cell
            } else {
                let cell = tableView.dequeueReusableCell(withIdentifier: "textField", for: indexPath) as! TextFieldCell
                cell.configure(label: "Context Note", value: config.contextNote, placeholder: "Additional details...") { [weak self] val in
                    self?.config.contextNote = val
                }
                return cell
            }

        // ── Capture Mode ──
        case .mode:
            if indexPath.row < CaptureMode.allCases.count {
                let mode = CaptureMode.allCases[indexPath.row]
                let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
                cell.textLabel?.text = mode.displayName
                cell.accessoryType = config.captureMode == mode ? .checkmark : .none
                return cell
            } else {
                // Dual sync ID field
                let cell = tableView.dequeueReusableCell(withIdentifier: "textField", for: indexPath) as! TextFieldCell
                cell.configure(label: "Sync ID", value: config.dualSyncID, placeholder: "Shared session ID for 2-phone sync") { [weak self] val in
                    self?.config.dualSyncID = val
                }
                cell.isHidden = config.captureMode != .dualSync
                return cell
            }

        // ── Timing ──
        case .timing:
            let cell = tableView.dequeueReusableCell(withIdentifier: "textField", for: indexPath) as! TextFieldCell
            switch indexPath.row {
            case 0:
                cell.configure(label: "FPS", value: "\(config.fps)", placeholder: "1-60") { [weak self] val in
                    if let v = Double(val) { self?.config.fps = min(max(v, 1), 60) }
                }
                cell.textField.keyboardType = .decimalPad
            case 1:
                cell.configure(label: "Record (sec)", value: "\(config.defaultRecordDuration)", placeholder: "Per emotion") { [weak self] val in
                    if let v = Double(val) { self?.config.defaultRecordDuration = max(1, v) }
                }
                cell.textField.keyboardType = .decimalPad
            default:
                cell.configure(label: "Prep (sec)", value: "\(config.prepDuration)", placeholder: "Countdown") { [weak self] val in
                    if let v = Double(val) { self?.config.prepDuration = max(0, v) }
                }
                cell.textField.keyboardType = .decimalPad
            }
            return cell

        // ── Emotions ──
        case .emotions:
            let cell = tableView.dequeueReusableCell(withIdentifier: "emotionCell", for: indexPath)
            let item = config.selectedEmotions[indexPath.row]
            var content = cell.defaultContentConfiguration()
            let durStr = item.duration.map { String(format: "%.1fs", $0) } ?? "default"
            content.text = item.displayName
            content.secondaryText = item.isCustom ? "Custom \u2022 \(durStr)" : durStr
            content.textProperties.font = .systemFont(ofSize: 16)
            content.secondaryTextProperties.font = .systemFont(ofSize: 12)
            content.secondaryTextProperties.color = .secondaryLabel
            cell.contentConfiguration = content
            cell.accessoryType = .checkmark
            return cell
        }
    }

    // MARK: - UITableViewDelegate

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)

        switch Section(rawValue: indexPath.section)! {
        case .subject:
            if indexPath.row == 1 { showContextPicker() }

        case .mode:
            if indexPath.row < CaptureMode.allCases.count {
                config.captureMode = CaptureMode.allCases[indexPath.row]
                tableView.reloadSections(IndexSet(integer: Section.mode.rawValue), with: .none)
            }

        case .timing:
            break

        case .emotions:
            // Tap to edit duration or remove
            let item = config.selectedEmotions[indexPath.row]
            showEmotionOptions(item: item, index: indexPath.row)
        }
    }

    override func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        return Section(rawValue: indexPath.section) == .emotions
    }

    override func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        if editingStyle == .delete && Section(rawValue: indexPath.section) == .emotions {
            config.selectedEmotions.remove(at: indexPath.row)
            tableView.deleteRows(at: [indexPath], with: .automatic)
            // Update section header count
            tableView.headerView(forSection: indexPath.section)?.textLabel?.text =
                "Emotions (\(config.selectedEmotions.count) selected)"
        }
    }

    // MARK: - Pickers

    private func showContextPicker() {
        let alert = UIAlertController(title: "Capture Context", message: nil, preferredStyle: .actionSheet)
        for ctx in CaptureContext.allCases {
            alert.addAction(UIAlertAction(title: ctx.displayName, style: .default) { [weak self] _ in
                self?.config.context = ctx
                self?.tableView.reloadSections(IndexSet(integer: Section.subject.rawValue), with: .none)
            })
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(alert, animated: true)
    }

    private func showEmotionOptions(item: EmotionItem, index: Int) {
        let alert = UIAlertController(title: item.displayName, message: "Set per-emotion options", preferredStyle: .alert)
        alert.addTextField {
            $0.placeholder = "Duration (blank = session default)"
            $0.keyboardType = .decimalPad
            if let dur = item.duration { $0.text = "\(dur)" }
        }
        alert.addAction(UIAlertAction(title: "Save", style: .default) { [weak self] _ in
            guard let self = self else { return }
            let dur = alert.textFields?[0].text.flatMap { Double($0) }
            self.config.selectedEmotions[index].duration = dur
            self.tableView.reloadRows(at: [IndexPath(row: index, section: Section.emotions.rawValue)], with: .none)
        })
        if item.isCustom {
            alert.addAction(UIAlertAction(title: "Remove", style: .destructive) { [weak self] _ in
                self?.config.selectedEmotions.remove(at: index)
                self?.tableView.reloadSections(IndexSet(integer: Section.emotions.rawValue), with: .automatic)
            })
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(alert, animated: true)
    }
}

// MARK: - TextFieldCell

/// Reusable cell with a label and an inline text field.
class TextFieldCell: UITableViewCell {
    let label = UILabel()
    let textField = UITextField()
    private var onChange: ((String) -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none

        label.font = .systemFont(ofSize: 15, weight: .medium)
        label.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        textField.font = .systemFont(ofSize: 15)
        textField.textColor = .secondaryLabel
        textField.textAlignment = .right
        textField.returnKeyType = .done
        textField.addTarget(self, action: #selector(textChanged), for: .editingChanged)
        textField.addTarget(self, action: #selector(textDone), for: .editingDidEndOnExit)

        let stack = UIStackView(arrangedSubviews: [label, textField])
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 10),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(label text: String, value: String, placeholder: String, onChange: @escaping (String) -> Void) {
        label.text = text
        textField.text = value
        textField.placeholder = placeholder
        self.onChange = onChange
    }

    @objc private func textChanged() { onChange?(textField.text ?? "") }
    @objc private func textDone() { textField.resignFirstResponder() }
}
