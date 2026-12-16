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
// The rest of this source file is not published.
