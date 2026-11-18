// Renders the rows of System Settings' "add input source" sheet without
// showing it: IntlPreferences' IPAddInputSourceSheetController is loaded off
// screen and its table delegate and bindings fill each row, as in Settings.
// Built sandboxed (see the Makefile target check-input-source), it reads the
// input source list from its own cache folder the way the sandboxed keyboard
// pane does, so a copy of the pane's cache shows what the pane shows.
// Exit 1 when Diva has no row with its name, or any row has no name.
import AppKit
import ObjectiveC

let divaID = "de.stroborobo.inputmethod.Diva"

@MainActor func main() -> Int32 {
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.prohibited)
    guard dlopen("/System/Library/PrivateFrameworks/IntlPreferences.framework/Versions/A/IntlPreferences", RTLD_NOW) != nil,
          let ctlCls = NSClassFromString("IPAddInputSourceSheetController") as? NSObject.Type,
          let srcCls = NSClassFromString("IPInputSource"),
          let ctl = ctlCls.perform(NSSelectorFromString("sharedController"))?.takeUnretainedValue() as? NSWindowController,
          let all = (srcCls as AnyObject).perform(NSSelectorFromString("sortedInputSources"))?.takeUnretainedValue() as? [NSObject]
    else { print("IntlPreferences has changed; the probe needs an update"); return 2 }
    ctl.setValue(all, forKey: "inputSources")
    _ = ctl.window  // loads the nib; never ordered front
    ctl.setValue(all, forKey: "languageFilteredInputSources")
    guard let table = ctl.value(forKey: "inputSourcesTableView") as? NSTableView, let col = table.tableColumns.first else {
        print("no table in the sheet; the probe needs an update"); return 2
    }
    table.reloadData()
    var divaRow: String?
    var nameless: [String] = []
    for r in 0..<table.numberOfRows {
        let source = (table.dataSource as AnyObject?)?.tableView?(table, objectValueFor: col, row: r) as? NSObject
        guard let cell = table.delegate?.tableView?(table, viewFor: col, row: r) as? NSTableCellView else { continue }
        cell.objectValue = source
        let id = source?.value(forKey: "inputSourceID") as? String ?? "?"
        let text = cell.textField?.stringValue ?? ""
        if id == divaID { divaRow = text }
        if text.isEmpty { nameless.append("\(id) (\(source?.value(forKey: "languageCode") as? String ?? "?"))") }
    }
    print("rows: \(table.numberOfRows)")
    print("Diva: \(divaRow.map { "\"\($0)\"" } ?? "no row")")
    print("rows without a name: \(nameless.isEmpty ? "none" : nameless.joined(separator: ", "))")
    return divaRow?.isEmpty == false && nameless.isEmpty ? 0 : 1
}

exit(MainActor.assumeIsolated { main() })
