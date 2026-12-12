import AppKit

final class SearchViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    private let matchMode = NSSegmentedControl(labels: ["All keywords", "Any keyword"], trackingMode: .selectOne, target: nil, action: nil)
    private let contact = NSTextField()
    private let chat = NSTextField()
    private let fromDate = NSDatePicker()
    private let fromTime = NSDatePicker()
    private let toDate = NSDatePicker()
    private let toTime = NSDatePicker()
    private let direction = NSSegmentedControl(labels: ["Any", "Sent", "Received"], trackingMode: .selectOne, target: nil, action: nil)
    private let service = NSPopUpButton()
    private let attachments = NSButton(checkboxWithTitle: "Attachments only", target: nil, action: nil)
    private let reactions = NSButton(checkboxWithTitle: "Skip reactions", target: nil, action: nil)
    private let searchButton = NSButton(title: "Search Messages", target: nil, action: nil)
    private let accessButton = NSButton(title: "Allow Messages Access", target: nil, action: nil)
    private let table = NSTableView()
    private let detail = NSTextView()
    private let status = NSTextField(labelWithString: "Enter keywords, a date, and a time, then search.")
    private let spinner = NSProgressIndicator()
    private var hits: [MessageHit] = []
    private var searching = false

    override func loadView() {
        let effect = NSVisualEffectView()
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.appearance = NSAppearance(named: .darkAqua)
        view = effect

        let formScroll = NSScrollView()
        formScroll.drawsBackground = false
        formScroll.hasVerticalScroller = true
        let form = makeForm()
        formScroll.documentView = form
        form.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            form.leadingAnchor.constraint(equalTo: formScroll.contentView.leadingAnchor),
            form.trailingAnchor.constraint(equalTo: formScroll.contentView.trailingAnchor),
            form.topAnchor.constraint(equalTo: formScroll.contentView.topAnchor),
        ])

        let split = NSSplitView()
        split.isVertical = true
        split.dividerStyle = .thin
        split.translatesAutoresizingMaskIntoConstraints = false
        split.addArrangedSubview(formScroll)
        split.addArrangedSubview(makeResults())

        let footer = makeFooter()
        view.addSubview(split)
        view.addSubview(footer)
        NSLayoutConstraint.activate([
            split.topAnchor.constraint(equalTo: view.topAnchor, constant: 8),
            split.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
            split.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),
            split.bottomAnchor.constraint(equalTo: footer.topAnchor),
            footer.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            footer.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            footer.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            footer.heightAnchor.constraint(equalToConstant: 28),
        ])
        split.setHoldingPriority(.defaultHigh + 1, forSubviewAt: 0)
        DispatchQueue.main.async { [weak split] in
            split?.setPosition(400, ofDividerAt: 0)
        }
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.makeFirstResponder(keywordEditor())
        if !MessagesQuery.canRead {
            status.stringValue = "Messages is locked. Click Allow Messages Access, turn on iSearch, then search."
        }
    }

    @objc func openAccess(_ sender: Any?) {
        DiskAccess.open()
    }

    private func makeForm() -> NSView {
        let form = NSStackView()
        form.orientation = .vertical
        form.alignment = .leading
        form.spacing = 14
        form.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 20, right: 16)
        form.translatesAutoresizingMaskIntoConstraints = false

        let keywordBox = NSTextView.scrollableTextView()
        keywordBox.borderType = .bezelBorder
        keywordBox.hasVerticalScroller = true
        if let editor = keywordBox.documentView as? NSTextView {
            editor.isRichText = false
            editor.font = .systemFont(ofSize: 14)
            editor.textColor = .textColor
            editor.insertionPointColor = cyan
            editor.isAutomaticQuoteSubstitutionEnabled = false
            editor.string = ""
            editor.identifier = NSUserInterfaceItemIdentifier("keywords")
        }
        keywordBox.translatesAutoresizingMaskIntoConstraints = false
        keywordBox.heightAnchor.constraint(equalToConstant: 110).isActive = true
        keywordBox.widthAnchor.constraint(greaterThanOrEqualToConstant: 320).isActive = true

        matchMode.selectedSegment = 0
        matchMode.segmentDistribution = .fillEqually
        matchMode.translatesAutoresizingMaskIntoConstraints = false
        matchMode.widthAnchor.constraint(equalToConstant: 320).isActive = true

        styleField(contact, "Phone or email")
        styleField(chat, "Chat or group name")
        configure(fromDate, elements: .yearMonthDay)
        configure(toDate, elements: .yearMonthDay)
        configure(fromTime, elements: .hourMinute)
        configure(toTime, elements: .hourMinute)
        let calendar = Calendar.current
        fromDate.dateValue = calendar.date(byAdding: .year, value: -1, to: Date()) ?? Date()
        toDate.dateValue = Date()
        fromTime.dateValue = calendar.date(bySettingHour: 0, minute: 0, second: 0, of: Date()) ?? Date()
        toTime.dateValue = Date()

        direction.selectedSegment = 0
        service.addItems(withTitles: ["Any service", "iMessage", "SMS", "RCS"])
        service.translatesAutoresizingMaskIntoConstraints = false
        service.widthAnchor.constraint(equalToConstant: 180).isActive = true
        reactions.state = .on

        searchButton.bezelStyle = .rounded
        searchButton.keyEquivalent = "\r"
        searchButton.keyEquivalentModifierMask = [.command]
        searchButton.target = self
        searchButton.action = #selector(runSearch)
        searchButton.controlSize = .large
        searchButton.font = .systemFont(ofSize: 14, weight: .semibold)
        searchButton.translatesAutoresizingMaskIntoConstraints = false
        searchButton.widthAnchor.constraint(equalToConstant: 320).isActive = true

        accessButton.bezelStyle = .rounded
        accessButton.target = self
        accessButton.action = #selector(openAccess)
        accessButton.translatesAutoresizingMaskIntoConstraints = false

        form.addArrangedSubview(heading("Find messages"))
        form.addArrangedSubview(section("Keywords"))
        form.addArrangedSubview(note("One keyword or phrase per line. Each match is its own result."))
        form.addArrangedSubview(keywordBox)
        form.addArrangedSubview(matchMode)
        form.addArrangedSubview(section("When"))
        form.addArrangedSubview(pair("From date", fromDate, "From time", fromTime))
        form.addArrangedSubview(pair("To date", toDate, "To time", toTime))
        form.addArrangedSubview(section("Who"))
        form.addArrangedSubview(labeled("Contact", contact))
        form.addArrangedSubview(labeled("Chat", chat))
        form.addArrangedSubview(labeled("Direction", direction))
        form.addArrangedSubview(section("Limit"))
        form.addArrangedSubview(labeled("Service", service))
        form.addArrangedSubview(attachments)
        form.addArrangedSubview(reactions)
        form.addArrangedSubview(searchButton)
        form.addArrangedSubview(accessButton)
        return form
    }

    private func keywordEditor() -> NSTextView? {
        guard let form = view.findTextView(identifier: "keywords") else { return nil }
        return form
    }

    private func makeResults() -> NSView {
        let split = NSSplitView()
        split.isVertical = false
        split.dividerStyle = .thin
        split.addArrangedSubview(makeTable())
        split.addArrangedSubview(makeInspector())
        return split
    }

    private func makeTable() -> NSScrollView {
        for spec in [("date", "Date", 150.0), ("contact", "Contact", 140.0), ("direction", "Direction", 84.0), ("service", "Service", 80.0), ("keyword", "Keyword", 110.0), ("message", "Match", 280.0)] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(spec.0))
            column.title = spec.1
            column.width = spec.2
            column.minWidth = 70
            table.addTableColumn(column)
        }
        table.delegate = self
        table.dataSource = self
        table.headerView = NSTableHeaderView()
        table.usesAlternatingRowBackgroundColors = true
        table.style = .inset
        table.rowHeight = 32
        table.backgroundColor = NSColor(srgbRed: 0.06, green: 0.08, blue: 0.11, alpha: 0.8)
        table.doubleAction = #selector(copySelection)
        table.target = self
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.documentView = table
        return scroll
    }

    private func makeInspector() -> NSView {
        let wrap = NSView()
        let title = NSTextField(labelWithAttributedString: tracked("MESSAGE", size: 11, color: muted))
        let copy = NSButton(title: "Copy", target: self, action: #selector(copySelection))
        copy.bezelStyle = .rounded
        copy.font = .systemFont(ofSize: 12)
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        if let text = scroll.documentView as? NSTextView {
            text.isEditable = false
            text.isSelectable = true
            text.drawsBackground = false
            text.font = .systemFont(ofSize: 14)
            text.textColor = .textColor
            text.string = "Results appear here after you search."
            text.identifier = NSUserInterfaceItemIdentifier("detail")
        }
        [title, copy, scroll].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            wrap.addSubview($0)
        }
        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: wrap.leadingAnchor, constant: 12),
            title.topAnchor.constraint(equalTo: wrap.topAnchor, constant: 10),
            copy.trailingAnchor.constraint(equalTo: wrap.trailingAnchor, constant: -8),
            copy.centerYAnchor.constraint(equalTo: title.centerYAnchor),
            scroll.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 6),
            scroll.leadingAnchor.constraint(equalTo: wrap.leadingAnchor, constant: 8),
            scroll.trailingAnchor.constraint(equalTo: wrap.trailingAnchor, constant: -4),
            scroll.bottomAnchor.constraint(equalTo: wrap.bottomAnchor, constant: -8),
        ])
        return wrap
    }

    private func makeFooter() -> NSView {
        let footer = NSView()
        footer.translatesAutoresizingMaskIntoConstraints = false
        status.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        status.textColor = muted
        status.lineBreakMode = .byTruncatingTail
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        [status, spinner].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            footer.addSubview($0)
        }
        NSLayoutConstraint.activate([
            status.leadingAnchor.constraint(equalTo: footer.leadingAnchor),
            status.centerYAnchor.constraint(equalTo: footer.centerYAnchor),
            status.trailingAnchor.constraint(lessThanOrEqualTo: spinner.leadingAnchor, constant: -8),
            spinner.trailingAnchor.constraint(equalTo: footer.trailingAnchor),
            spinner.centerYAnchor.constraint(equalTo: footer.centerYAnchor),
        ])
        return footer
    }

    private func heading(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 22, weight: .semibold)
        label.textColor = .labelColor
        return label
    }

    private func section(_ text: String) -> NSTextField {
        NSTextField(labelWithAttributedString: tracked(text.uppercased(), size: 11, color: cyan))
    }

    private func note(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 12)
        label.textColor = muted
        return label
    }

    private func labeled(_ title: String, _ control: NSView) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 12, weight: .medium)
        label.textColor = .secondaryLabelColor
        control.translatesAutoresizingMaskIntoConstraints = false
        control.widthAnchor.constraint(greaterThanOrEqualToConstant: 220).isActive = true
        let stack = NSStackView(views: [label, control])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        return stack
    }

    private func pair(_ leftTitle: String, _ left: NSView, _ rightTitle: String, _ right: NSView) -> NSView {
        let row = NSStackView(views: [labeled(leftTitle, left), labeled(rightTitle, right)])
        row.orientation = .horizontal
        row.spacing = 12
        row.alignment = .bottom
        return row
    }

    private func styleField(_ field: NSTextField, _ placeholder: String) {
        field.placeholderString = placeholder
        field.font = .systemFont(ofSize: 13)
        field.bezelStyle = .roundedBezel
        field.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(equalToConstant: 320).isActive = true
    }

    private func configure(_ picker: NSDatePicker, elements: NSDatePicker.ElementFlags) {
        picker.datePickerStyle = .textField
        picker.datePickerElements = elements
        picker.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
    }

    private var cyan: NSColor { NSColor(srgbRed: 0.4, green: 0.9, blue: 0.98, alpha: 1) }
    private var muted: NSColor { NSColor(srgbRed: 0.62, green: 0.74, blue: 0.8, alpha: 1) }

    private func tracked(_ text: String, size: CGFloat, color: NSColor) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: size, weight: .semibold),
            .foregroundColor: color,
            .kern: 1.4,
        ])
    }

    @objc private func runSearch() {
        guard !searching else { return }
        guard MessagesQuery.canRead else {
            status.stringValue = "Full Disk Access is still off for iSearch."
            DiskAccess.open()
            return
        }
        guard let editor = keywordEditor() else { return }
        let words = editor.string
            .split(whereSeparator: { $0 == "\n" || $0 == "," })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var start = combine(fromDate, fromTime)
        var end = combine(toDate, toTime)
        if end < start { swap(&start, &end) }
        searching = true
        searchButton.isEnabled = false
        spinner.startAnimation(nil)
        status.stringValue = "Searching…"
        let criteria = MessageCriteria(
            keywords: words,
            matchAll: matchMode.selectedSegment == 0,
            contact: contact.stringValue,
            chat: chat.stringValue,
            from: start,
            to: end,
            direction: MessageDirection(rawValue: direction.selectedSegment) ?? .any,
            service: MessageService(rawValue: service.indexOfSelectedItem) ?? .any,
            attachmentsOnly: attachments.state == .on,
            skipReactions: reactions.state == .on
        )
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try MessagesQuery.fetch(criteria) }
            DispatchQueue.main.async { self?.apply(result, words: words) }
        }
    }

    private func combine(_ day: NSDatePicker, _ time: NSDatePicker) -> Date {
        let calendar = Calendar.current
        let dateParts = calendar.dateComponents([.year, .month, .day], from: day.dateValue)
        let timeParts = calendar.dateComponents([.hour, .minute], from: time.dateValue)
        var parts = DateComponents()
        parts.year = dateParts.year
        parts.month = dateParts.month
        parts.day = dateParts.day
        parts.hour = timeParts.hour
        parts.minute = timeParts.minute
        return calendar.date(from: parts) ?? day.dateValue
    }

    private func apply(_ result: Result<[MessageHit], Error>, words: [String]) {
        searching = false
        searchButton.isEnabled = true
        spinner.stopAnimation(nil)
        switch result {
        case .success(let found):
            hits = found
            table.reloadData()
            if found.isEmpty {
                table.deselectAll(nil)
                setDetail("No messages matched those conditions.")
                status.stringValue = words.isEmpty ? "No messages in that date and time range." : "No messages matched."
            } else {
                table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
                show(found[0])
                let capped = found.count >= 500 && words.isEmpty
                status.stringValue = capped
                    ? "500 newest messages. Add a keyword or shorten the dates."
                    : "\(found.count) match\(found.count == 1 ? "" : "es")."
            }
        case .failure(let error):
            hits = []
            table.reloadData()
            setDetail(error.localizedDescription)
            status.stringValue = error.localizedDescription
        }
    }

    private func show(_ hit: MessageHit) {
        let who = hit.contact.isEmpty ? "Unknown" : hit.contact
        let way = hit.fromMe ? "Sent" : "Received"
        let extra = hit.attachment ? "\nAttachment" : ""
        let matched = hit.keyword.isEmpty ? "" : "\nKeyword  \(hit.keyword)\n\(hit.line)\n"
        let body = hit.body.isEmpty ? "No text." : hit.body
        setDetail("\(who)\n\(hit.sent)  ·  \(way)  ·  \(hit.service)\(extra)\n\(matched)\n\(body)")
    }

    private func setDetail(_ text: String) {
        view.findTextView(identifier: "detail")?.string = text
    }

    @objc private func copySelection() {
        let row = table.selectedRow
        guard hits.indices.contains(row) else { return }
        NSPasteboard.general.clearContents()
        let hit = hits[row]
        let copied = hit.line.isEmpty ? hit.body : hit.line
        NSPasteboard.general.setString(copied, forType: .string)
        status.stringValue = "Copied."
    }

    func numberOfRows(in tableView: NSTableView) -> Int { hits.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let hit = hits[row]
        let id = tableColumn?.identifier.rawValue ?? ""
        let cell = tableView.makeView(withIdentifier: NSUserInterfaceItemIdentifier(id), owner: self) as? NSTableCellView ?? makeCell(id)
        let text: String
        let font: NSFont
        let color: NSColor
        switch id {
        case "date":
            text = hit.sent
            font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
            color = .labelColor
        case "contact":
            text = hit.contact.isEmpty ? "Unknown" : hit.contact
            font = .monospacedSystemFont(ofSize: 12, weight: .regular)
            color = .labelColor
        case "direction":
            text = hit.fromMe ? "Sent" : "Received"
            font = .systemFont(ofSize: 12, weight: .medium)
            color = hit.fromMe ? cyan : .secondaryLabelColor
        case "service":
            text = hit.service.isEmpty ? "—" : hit.service
            font = .monospacedSystemFont(ofSize: 11, weight: .regular)
            color = .secondaryLabelColor
        case "keyword":
            text = hit.keyword.isEmpty ? "—" : hit.keyword
            font = .monospacedSystemFont(ofSize: 12, weight: .semibold)
            color = cyan
        default:
            let match = hit.line.isEmpty ? hit.body : hit.line
            text = match.isEmpty ? (hit.attachment ? "Attachment" : "") : match
            font = .systemFont(ofSize: 13)
            color = .labelColor
        }
        cell.textField?.stringValue = text
        cell.textField?.font = font
        cell.textField?.textColor = color
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let row = table.selectedRow
        guard hits.indices.contains(row) else { return }
        show(hits[row])
    }

    private func makeCell(_ id: String) -> NSTableCellView {
        let cell = NSTableCellView()
        cell.identifier = NSUserInterfaceItemIdentifier(id)
        let text = NSTextField(labelWithString: "")
        text.lineBreakMode = .byTruncatingTail
        text.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(text)
        cell.textField = text
        NSLayoutConstraint.activate([
            text.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            text.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
            text.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }
}

private extension NSView {
    func findTextView(identifier: String) -> NSTextView? {
        if let text = self as? NSTextView, text.identifier?.rawValue == identifier { return text }
        for child in subviews {
            if let found = child.findTextView(identifier: identifier) { return found }
        }
        return nil
    }
}
