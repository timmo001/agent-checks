import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Panel {
  id: root
  moduleName: "timmo.agent-checks"

  property var anchorItem: null
  property var hostWidget: null
  property var service: null

  // "agent" picks a launcher for agentKind.
  property string view: "checks"
  property string cwd: ""
  // Set when Herdr opened the panel for a pane; otherwise actions use the
  // pane focused when they run.
  property string requestedPane: ""
  readonly property string paneId: requestedPane || (service ? service.paneId : "")
  property string expandedKey: ""

  property var checkout: null
  property string statusError: ""
  property var ciReport: null
  property string ciReportKey: ""
  property string ciReportError: ""
  property string lintError: ""
  property var launchers: []
  property string launchersError: ""
  property string agentKind: ""
  property bool agentWorktree: false
  property int agentRun: -1
  property string actionError: ""
  // The row whose action is running or failed, which shows its status.
  property string actionKey: ""
  property string copiedKey: ""

  readonly property var barIdentity: hostWidget || root
  readonly property color contentForeground: bar ? bar.foreground : Commons.Color.foreground
  readonly property string contentFontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property color urgentColor: bar ? bar.urgent : Commons.Color.urgent
  readonly property StatusColors status: StatusColors {}
  readonly property PanelLook look: PanelLook { foreground: root.contentForeground }
  readonly property color warningColor: status.warning
  readonly property color successColor: status.ok
  readonly property color mutedColor: look.muted
  readonly property real now: service ? service.currentTime : Date.now()

  readonly property bool ready: service !== null && service.ready && cwd !== ""
  readonly property var ci: checkout ? checkout.ci : null
  readonly property var lint: checkout ? checkout.lint : null
  readonly property var runs: service ? service.ciRuns(ci) : []
  readonly property var failedRuns: runs.filter(function(run) { return service.attention(run.conclusion) })
  readonly property string ciTone: service && checkout ? service.ciTone(ci, checkout.ciError) : "none"
  readonly property string lintTone: service ? service.lintTone(lint) : "none"
  readonly property var reviews: checkout ? checkout.reviews : null
  readonly property string reviewsTone: service && checkout ? service.reviewsTone(reviews, checkout.reviewsError) : "none"
  readonly property var threads: reviews ? reviews.threads : []
  readonly property var lintChecks: lint && lint.result ? lint.result.checks : []
  readonly property var failingChecks: lintChecks.filter(function(check) { return check.status === "failed" || check.status === "timedOut" })
  readonly property bool ciReady: ciReport !== null && ciReportKey === failedRunsKey
  readonly property string failedRunsKey: ci ? failedRuns.map(function(run) {
    return run.id + "." + run.run_attempt
  }).join(",") : ""

  readonly property var ciSection: sectionState("ci")
  readonly property var lintSection: sectionState("lint")
  readonly property var reviewsSection: sectionState("reviews")
  readonly property var launcherRows: launchers.map(function(launcher) {
    return { key: "launcher:" + launcher.id, action: "launcher", launcher: launcher.id, primaryText: launcher.label, icon: "󱚣" }
  })
  readonly property var sections: [
    { kind: "ci", title: "CI", icon: "", rows: sectionRows("ci") },
    { kind: "lint", title: "Lint", icon: "", rows: sectionRows("lint") },
    { kind: "reviews", title: "Reviews", icon: "", rows: sectionRows("reviews") }
  ]
  // Sections the user collapsed; opening the panel on a section expands it.
  property var collapsedSections: ({})
  // Each heading is a toggle row, so the keyboard reaches it before its rows.
  readonly property var panelRows: view === "agent"
    ? [backRow()].concat(launcherRows)
    : sections.reduce(function(rows, section) {
        return rows.concat([toggleRow(section.kind)], section.rows.map(function(row) {
          return Object.assign({ section: section.kind }, row)
        }))
      }, [])
  // Rows in collapsed sections leave keyboard navigation.
  readonly property var navigationRows: panelRows.filter(function(row) {
    return row.kind === "toggle" || !row.section || sectionExpanded(row.section)
  })

  function toggleRow(kind) {
    return { key: "toggle:" + kind, kind: "toggle", section: kind }
  }

  function sectionExpanded(kind) {
    return collapsedSections[kind] !== true
  }

  function toggleSection(kind) {
    var next = Object.assign({}, collapsedSections)
    next[kind] = sectionExpanded(kind)
    collapsedSections = next
  }

  function expandSection(kind) {
    if (sectionExpanded(kind)) return
    toggleSection(kind)
  }

  // reset() lands on the first heading, so move on to the first row.
  function selectFirstRow() {
    var index = filterController.navigationEntries.findIndex(function(entry) {
      return entry.navigation !== true && entry.kind !== "toggle"
    })
    if (index >= 0) filterController.selectIndex(index)
  }

  // Each section's status, message and the retry action its refresh button runs.
  function sectionState(kind) {
    if (!service) return { status: "error", message: "The Agent Checks service is not loaded", retry: "" }
    if (!service.ready)
      return { status: service.errorText ? "error" : "loading", message: service.errorText || "Finding the Herdr plugin", retry: "" }
    if (statusError) return { status: "error", message: statusError, retry: "status" }
    if (!checkout) return { status: "loading", message: "Reading " + cwd, retry: "" }
    if (kind === "ci") return ciState()
    return kind === "lint" ? lintState() : reviewsState()
  }

  function sectionFor(kind) {
    if (kind === "ci") return ciSection
    return kind === "lint" ? lintSection : reviewsSection
  }

  function toneFor(kind) {
    if (kind === "ci") return ciTone
    return kind === "lint" ? lintTone : reviewsTone
  }

  function watcherState(what) {
    return { status: "stale", message: !checkout.watched
      ? "The watcher is not following this checkout. Start it to see " + what + "."
      : "The watcher last updated " + relative(service.updated) + ".", retry: "watcher" }
  }

  function ciState() {
    if (!checkout.watched || service.stale) return watcherState("CI")
    if (!checkout.target) return { status: "empty", message: "Not on a branch with a GitHub remote", retry: "" }
    if (checkout.ciError) return { status: "error", message: checkout.ciError, retry: "status" }
    if (checkout.ciPending) return { status: "loading", message: "Waiting for GitHub", retry: "" }
    if (!ci) return { status: "empty", message: checkout.target.branch + " has not been pushed", retry: "" }
    if (ciTone === "failed") {
      if (ciReportError) return { status: "error", message: ciReportError, retry: "ci" }
      if (!ciReady) return { status: "loading", message: "Fetching failed-step logs", retry: "" }
      return { status: "loaded", message: "", retry: "" }
    }
    if (ciTone === "running") return { status: "running", message: inProgressText(), retry: "" }
    if (ciTone === "ok") return { status: "empty", message: "All runs passed" + previousText(), retry: "" }
    return { status: "empty", message: "No workflow runs on " + shortSha(ci.sha), retry: "" }
  }

  function lintState() {
    if (lintError) return { status: "error", message: lintError, retry: "lint" }
    if (!lint) return { status: lintProcess.running ? "loading" : "empty",
      message: lintProcess.running ? "Checking the working tree" : "No lint result yet", retry: lintProcess.running ? "" : "lint" }
    if (lint.running) return { status: "running", message: "Lint running" + (lint.started ? " since " + relative(lint.started) : ""), retry: "" }
    var result = lint.result
    if (!result) return { status: "empty", message: "No lint result yet", retry: "lint" }
    if (result.status === "error") return { status: "error", message: "Lint could not run: " + (result.error || "unknown error"), retry: "lint" }
    if (result.status === "unconfigured") return { status: "empty", message: "No lint checks configured", retry: "" }
    if (result.status === "clean")
      return { status: "empty", message: "Clean · " + result.files + " changed file" + (result.files === 1 ? "" : "s") + " · " + relative(result.finished), retry: "lint" }
    return { status: "loaded", message: "", retry: "" }
  }

  function reviewsState() {
    if (!checkout.watched || service.stale) return watcherState("reviews")
    if (!checkout.target) return { status: "empty", message: "Not on a branch with a GitHub remote", retry: "" }
    if (checkout.reviewsError) return { status: "error", message: checkout.reviewsError, retry: "status" }
    if (checkout.reviewsPending) return { status: "loading", message: "Waiting for GitHub", retry: "" }
    if (!reviews) return { status: "empty", message: checkout.target.branch + " has no open pull request", retry: "" }
    if (reviews.state === "open") return { status: "loaded", message: "", retry: "" }
    if (reviews.state === "requested")
      return { status: "running", message: "Review requested from " + reviews.botRequests.join(", "), retry: "" }
    return { status: "empty", message: "No open review threads on #" + reviews.number, retry: "" }
  }

  function sectionRows(kind) {
    if (kind === "ci")
      return runs.map(function(run) {
        return { key: "run:" + run.id, run: run, primaryText: run.name || run.display_title, secondaryText: runText(run) }
      }).concat(ciTone === "failed" ? actionRows("ci") : [])
    if (kind === "reviews")
      return threads.map(function(thread) {
        var first = thread.comments.length ? thread.comments[0] : null
        return { key: "thread:" + thread.id, thread: thread, primaryText: thread.location,
          secondaryText: first ? first.author + ": " + first.body.replace(/\s+/g, " ") : "" }
      }).concat(reviewsTone === "failed" ? actionRows("reviews") : [])
        .concat(reviews ? [actionRow("reviews", "pr", "Open #" + reviews.number + " in the browser", "󰖟")] : [])
    return lintChecks.map(function(check) {
      return { key: "check:" + check.name, check: check, primaryText: check.name, secondaryText: checkText(check) }
    }).concat(lintTone === "failed" ? actionRows("lint") : [])
  }

  function backRow() {
    return { key: "action:back", action: "back", navigation: true, primaryText: "Back" }
  }

  function actionRow(kind, action, label, icon) {
    return { key: "action:" + kind + ":" + action, action: action, kind: kind, primaryText: label, icon: icon }
  }

  function actionRows(kind) {
    var rows = [
      actionRow(kind, "paste", "Paste into " + (paneId || "the agent"), "󰆒"),
      actionRow(kind, "copy", copiedKey === kind ? "Copied" : "Copy the prompt", "󰆏"),
      actionRow(kind, "launch", "Fix in a new agent here", "󱚣")
    ]
    if (kind === "ci") {
      rows.push(actionRow(kind, "worktree", "Fix in a new agent in a worktree", "󰙅"))
      rows.push(actionRow(kind, "browser", "Open the Actions page", "󰖟"))
    }
    return rows
  }

  function summaryText(kind) {
    var state = sectionFor(kind)
    if (state.status !== "loaded") return state.message
    if (kind === "ci") return failedRuns.length + " failed run" + (failedRuns.length === 1 ? "" : "s") + previousText()
    if (kind === "reviews") return threads.length + " open thread" + (threads.length === 1 ? "" : "s") + " on #" + reviews.number
    var failed = failingChecks.length
    return failed + " failing check" + (failed === 1 ? "" : "s")
  }

  function toneColor(tone) {
    if (tone === "failed" || tone === "error") return urgentColor
    if (tone === "running") return warningColor
    if (tone === "ok") return successColor
    return mutedColor
  }

  function overallTone() {
    var tones = ["failed", "running", "ok"]
    for (let i = 0; i < tones.length; i++)
      if (ciTone === tones[i] || lintTone === tones[i] || reviewsTone === tones[i]) return tones[i]
    return "none"
  }

  function stateColor(kind) {
    var status = sectionFor(kind).status
    if (status === "error") return urgentColor
    if (status === "stale" || status === "running") return warningColor
    if (status === "loaded") return toneColor(toneFor(kind))
    return mutedColor
  }

  function toneIcon(tone) {
    if (tone === "failed") return "󰅚"
    if (tone === "error") return "󰀪"
    if (tone === "running") return "󰦖"
    if (tone === "ok") return "󰗠"
    return "󰋙"
  }

  function stateIcon(status) {
    if (status === "error") return "󰅚 "
    if (status === "stale") return "󰀪 "
    if (status === "running") return "󰦖 "
    if (status === "loading") return "󰔟 "
    return ""
  }

  function runTone(run) {
    if (service.attention(run.conclusion)) return "failed"
    if (run.status !== "completed") return "running"
    return run.conclusion === "success" ? "ok" : "none"
  }

  function runText(run) {
    return (run.status === "completed" ? (run.conclusion || "completed") : run.status.replace("_", " "))
      + (run.run_attempt > 1 ? " · attempt " + run.run_attempt : "")
  }

  function checkTone(check) {
    if (check.status === "passed") return "ok"
    if (check.status === "skipped") return "none"
    return "failed"
  }

  function checkText(check) {
    if (check.status === "skipped") return "skipped · no matching changed files · " + check.command
    if (check.status === "passed") return "passed" + (check.durationMs !== null ? " in " + (check.durationMs / 1000).toFixed(1) + "s" : "") + " · " + check.command
    if (check.status === "timedOut") return "timed out · " + check.command
    return "failed · " + check.command
  }

  function inProgressText() {
    var count = runs.filter(function(run) { return run.status !== "completed" }).length
    return count + " run" + (count === 1 ? "" : "s") + " in progress" + previousText()
  }

  function previousText() {
    if (!ci || ci.runs.length > 0 || !ci.previous) return ""
    var behind = ci.previous.commitsBehind
    return " · from " + behind + " commit" + (behind === 1 ? "" : "s") + " ago"
  }

  function shortSha(sha) { return String(sha || "").slice(0, 7) }

  // Names the pushed commit the shown runs belong to, which is an older one
  // when the latest commit has no runs yet.
  function ciBadge() {
    if (!ci || view !== "checks") return ""
    if (ci.runs.length === 0 && ci.previous) {
      const behind = ci.previous.commitsBehind
      return "CI on " + shortSha(ci.previous.sha) + " (" + behind + " commit" + (behind === 1 ? "" : "s") + " older)"
    }
    return "CI on " + shortSha(ci.sha)
  }

  function span(milliseconds) {
    var seconds = Math.max(0, Math.round(milliseconds / 1000))
    if (seconds < 60) return seconds + "s"
    var minutes = Math.round(seconds / 60)
    if (minutes < 60) return minutes + "m"
    var hours = Math.round(minutes / 60)
    if (hours < 48) return hours + "h"
    return Math.round(hours / 24) + "d"
  }

  function relative(timestamp) {
    if (!timestamp) return ""
    var difference = Math.max(0, now - timestamp)
    return difference < 60000 ? "just now" : span(difference) + " ago"
  }

  function reportFor(run) {
    if (!ciReady) return null
    for (let i = 0; i < ciReport.runs.length; i++)
      if (ciReport.runs[i].id === run.id) return ciReport.runs[i]
    return null
  }

  function heroMeta() {
    if (checkout && checkout.target) return checkout.target.repository + " · " + checkout.target.branch
    return checkout ? checkout.root : cwd
  }

  function cli(args) {
    return service.command(args.concat(["--cwd", cwd, "--json"]))
  }

  // Paste and launch act on the pane Herdr opened the panel for, or else the
  // pane focused when they run.
  function paneArgs() {
    return requestedPane ? ["--pane", requestedPane] : []
  }

  function refreshStatus() {
    if (!ready || statusProcess.running) return
    statusProcess.command = cli(["status"])
    statusProcess.running = true
  }

  function runLint(force) {
    if (!ready || lintProcess.running) return
    lintError = ""
    lintProcess.scope = ""
    lintProcess.command = cli(["lint", "check"].concat(force ? ["--force"] : []))
    lintProcess.running = true
  }

  // Runs every check, or only the named one, whether or not files changed.
  function runChecks(name) {
    if (!ready || lintProcess.running) return
    lintError = ""
    lintProcess.scope = name ? "check:" + name : "all"
    lintProcess.command = cli(["lint", "check", "--all"].concat(name ? ["--only", name] : []))
    lintProcess.running = true
  }

  function checkRunning(name) {
    return lintProcess.running && (lintProcess.scope === "all" || lintProcess.scope === "check:" + name)
  }

  function loadCiReport() {
    if (!ready || ciTone !== "failed" || ciProcess.running || ciReportKey === failedRunsKey) return
    ciReportError = ""
    ciProcess.key = failedRunsKey
    ciProcess.command = cli(["ci", "logs"])
    ciProcess.running = true
  }

  function retry(action) {
    if (action === "status") { statusError = ""; refreshStatus() }
    else if (action === "watcher") { service.startWatcher(); refreshSoon.restart() }
    else if (action === "ci") { ciReportKey = ""; ciReport = null; loadCiReport() }
    else if (action === "lint") runLint(true)
    else if (action === "reviews") refreshStatus()
  }

  function refresh() {
    refreshStatus()
    loadCiReport()
    runLint(false)
  }

  function runAction(args, closeOnSuccess, key) {
    if (actionProcess.running) return
    actionError = ""
    actionKey = key
    actionProcess.closeOnSuccess = closeOnSuccess
    actionProcess.command = cli(args)
    actionProcess.running = true
  }

  function promptFor(kind) {
    if (kind === "ci") return ciReady ? ciReport.prompt : ""
    if (!checkout) return ""
    return (kind === "lint" ? checkout.lintPrompt : checkout.reviewsPrompt) || ""
  }

  function copy(kind) {
    var text = promptFor(kind)
    if (!text) return
    Quickshell.execDetached(["bash", "-c", "printf %s \"$1\" | wl-copy", "bash", text])
    copiedKey = kind
    copiedReset.restart()
  }

  function showAgentPicker(kind, worktree, run) {
    agentKind = kind
    agentWorktree = worktree
    agentRun = run === undefined ? -1 : run
    launchers = []
    launchersError = ""
    launchersProcess.command = cli(["launchers"])
    launchersProcess.running = true
    showView("agent")
  }

  function launch(entry) {
    var args = ["launch", "--kind", agentKind, "--launcher", entry.launcher].concat(paneArgs())
    if (agentWorktree) args.push("--worktree")
    if (agentRun >= 0) args = args.concat(["--run", String(agentRun)])
    runAction(args, true, entry.key)
  }

  function activateAction(entry) {
    if (entry.action === "back") showView("checks")
    else if (entry.action === "paste") runAction(["paste", "--kind", entry.kind].concat(paneArgs()), true, entry.key)
    else if (entry.action === "copy") copy(entry.kind)
    else if (entry.action === "launch") showAgentPicker(entry.kind, false)
    else if (entry.action === "worktree") showAgentPicker("ci", true)
    else if (entry.action === "browser") runAction(["browser"], false, entry.key)
    else if (entry.action === "pr" && reviews) Qt.openUrlExternally(reviews.url)
    else if (entry.action === "launcher") launch(entry)
  }

  function activateEntry(entry) {
    if (!entry) return
    if (entry.kind === "toggle") { toggleSection(entry.section); return }
    if (entry.action) { activateAction(entry); return }
    expandedKey = expandedKey === entry.key ? "" : entry.key
    Qt.callLater(scrollCursorIntoView)
  }

  function showView(next) {
    view = next
    actionError = ""
    filterController.reset()
    if (next === "checks") Qt.callLater(selectFirstRow)
    panelFlick.contentY = 0
  }

  // `request` is { mode, cwd, pane }; mode ci, lint or reviews scrolls to that
  // section. Empty values fall back to the focused pane.
  function open(request) {
    var nextCwd = request.cwd || (service ? service.repositoryPath : "")
    if (nextCwd !== cwd) {
      checkout = null
      ciReport = null
      ciReportKey = ""
    }
    cwd = nextCwd
    requestedPane = request.pane || ""
    statusError = ""
    ciReportError = ""
    lintError = ""
    var mode = request.mode || "overview"
    expandedKey = ""
    showView("checks")
    refresh()
    controller.show()
    Qt.callLater(function() {
      if (mode !== "overview") focusSection(mode)
      filterController.forceActiveFocus()
    })
  }
  function close() { controller.hide() }
  function toggle() { if (opened) close(); else open({ mode: "overview" }) }

  // Expands the section, selects its first row, or its heading when it has
  // none, and scrolls the heading to the top.
  function focusSection(kind) {
    var index = sections.findIndex(function(section) { return section.kind === kind })
    if (index < 0) return
    expandSection(kind)
    filterController.selectIndex(filterController.indexForKey(sections[index].rows.length > 0
      ? sections[index].rows[0].key : "toggle:" + kind))
    var item = sectionRepeater.itemAt(index)
    if (item)
      panelFlick.contentY = Math.min(item.mapToItem(contentColumn, 0, 0).y,
        Math.max(0, panelFlick.contentHeight - panelFlick.height))
  }

  function itemForEntry(entry) {
    if (!entry) return null
    if (entry.navigation === true) return panelHeader
    if (view === "agent") return launcherRepeater.itemAt(launcherRows.indexOf(entry))
    if (entry.kind === "toggle") {
      const headingIndex = sections.findIndex(function(section) { return section.kind === entry.section })
      const headingItem = sectionRepeater.itemAt(headingIndex)
      return headingItem ? headingItem.heading : null
    }
    for (let i = 0; i < sections.length; i++) {
      const sectionItem = sectionRepeater.itemAt(i)
      if (!sectionItem) continue
      const index = sections[i].rows.findIndex(function(row) { return row.key === entry.key })
      if (index >= 0) return sectionItem.rowAt(index)
    }
    return null
  }

  function scrollCursorIntoView() {
    var item = itemForEntry(filterController.selectedEntry())
    if (!item) return
    var point = item.mapToItem(contentColumn, 0, 0)
    if (point.y < panelFlick.contentY) panelFlick.contentY = point.y
    else if (point.y + item.height > panelFlick.contentY + panelFlick.height)
      panelFlick.contentY = point.y + item.height - panelFlick.height
  }

  onReadyChanged: if (opened && ready) refresh()
  onFailedRunsKeyChanged: if (opened) loadCiReport()
  onCiToneChanged: if (opened) loadCiReport()

  Connections {
    target: root.service
    function onPublished() { if (root.opened) root.refreshStatus() }
  }

  Process {
    id: statusProcess
    stdout: StdioCollector {
      id: statusOutput
      waitForEnd: true
    }
    stderr: StdioCollector { id: statusErrors; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode !== 0) {
        root.statusError = String(statusErrors.text || "Could not read the checkout status").trim()
        return
      }
      try {
        root.checkout = JSON.parse(statusOutput.text)
        root.statusError = ""
      } catch (error) {
        root.statusError = "Invalid checkout status"
      }
    }
  }

  Process {
    id: lintProcess
    property string scope: ""
    stdout: StdioCollector { waitForEnd: true }
    stderr: StdioCollector { id: lintErrors; waitForEnd: true }
    onRunningChanged: if (running) root.refreshStatus()
    onExited: function(exitCode) {
      if (exitCode !== 0) root.lintError = String(lintErrors.text || "Lint could not run").trim()
      root.refreshStatus()
    }
  }

  Process {
    id: ciProcess
    property string key: ""
    stdout: StdioCollector { id: ciOutput; waitForEnd: true }
    stderr: StdioCollector { id: ciErrors; waitForEnd: true }
    onExited: function(exitCode) {
      root.ciReportKey = ciProcess.key
      if (exitCode !== 0) {
        root.ciReport = null
        root.ciReportError = String(ciErrors.text || "Could not fetch the failed runs").trim()
        return
      }
      try { root.ciReport = JSON.parse(ciOutput.text) }
      catch (error) { root.ciReportError = "Invalid CI report" }
    }
  }

  Process {
    id: launchersProcess
    stdout: StdioCollector { id: launchersOutput; waitForEnd: true }
    stderr: StdioCollector { id: launchersErrors; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode !== 0) {
        root.launchersError = String(launchersErrors.text || "Could not list agents").trim()
        return
      }
      try { root.launchers = JSON.parse(launchersOutput.text) }
      catch (error) { root.launchersError = "Invalid launcher list" }
    }
  }

  Process {
    id: actionProcess
    property bool closeOnSuccess: false
    stdout: StdioCollector { waitForEnd: true }
    stderr: StdioCollector { id: actionErrors; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode !== 0) root.actionError = String(actionErrors.text || "The action failed").trim()
      else if (actionProcess.closeOnSuccess) root.close()
    }
  }

  Timer {
    id: refreshSoon
    interval: 2000
    onTriggered: root.refreshStatus()
  }

  Timer {
    id: copiedReset
    interval: 2000
    onTriggered: root.copiedKey = ""
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    focusTarget: filterController
    contentWidth: panel.fittedContentWidth(Style.space(560))
    contentHeight: panel.fittedContentHeight(contentColumn.implicitHeight, panel.screenH * 0.8)

    FilterablePanel {
      id: filterController
      anchors.fill: parent
      model: root.panelRows
      navigationModel: root.navigationRows
      bypassFilter: true
      backOnEmptyFilter: root.view === "agent"
      onActivateRequested: function(entry) { root.activateEntry(entry) }
      onBackRequested: root.activateAction({ action: "back" })
      onRevealRequested: Qt.callLater(root.scrollCursorIntoView)
      onCloseRequested: {
        if (root.view === "agent") root.showView("checks")
        else root.close()
      }
      onRefreshRequested: root.refresh()

      PanelFlickable {
        id: panelFlick
        anchors.fill: parent
        contentWidth: width
        contentHeight: contentColumn.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        interactive: contentHeight > height
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        Column {
          id: contentColumn
          width: panelFlick.width
          spacing: Style.space(12)

          PanelHeader {
            id: panelHeader
            backText: root.view === "agent" ? "Back" : ""
            backHasCursor: filterController.cursorIndex === filterController.indexForKey("action:back")
            onBackHovered: filterController.cursorIndex = filterController.indexForKey("action:back")
            onBackActivated: root.activateAction({ action: "back" })
            title: root.view === "agent" ? "Fix in a new agent" : "Agent Checks"
            meta: root.heroMeta()
            detail: root.ciBadge()
            foreground: root.contentForeground
            fontFamily: root.contentFontFamily
            look: root.look
            iconComponent: Component {
              Text {
                text: "\uF52E"
                color: root.toneColor(root.overallTone())
                font.family: root.contentFontFamily
                font.pixelSize: Style.font.title
              }
            }
          }

          PanelCard {
            visible: root.view === "agent"
            look: root.look

            Repeater {
              id: launcherRepeater
              model: root.view === "agent" ? root.launcherRows : []
              delegate: rowDelegate
            }

            EmptyState {
              visible: root.view === "agent" && (launchersProcess.running || root.launchersError !== "" || root.launchers.length === 0)
              look: root.look
              fontFamily: root.contentFontFamily
              text: launchersProcess.running ? "Finding agents" : (root.launchersError || "No agents can be launched here")
              color: root.launchersError ? root.urgentColor : root.look.muted
            }
          }

          Repeater {
            id: sectionRepeater
            model: root.view === "checks" ? root.sections : []

            PanelCard {
              id: sectionColumn
              required property var modelData
              readonly property alias heading: sectionHeading
              readonly property var info: root.sectionFor(modelData.kind)
              look: root.look

              function rowAt(index) {
                return rowRepeater.itemAt(index)
              }

              SectionHeading {
                id: sectionHeading
                width: parent.width
                title: sectionColumn.modelData.title
                icon: sectionColumn.modelData.icon
                foreground: root.contentForeground
                fontFamily: root.contentFontFamily
                refreshable: true
                collapsible: true
                expanded: root.sectionExpanded(sectionColumn.modelData.kind)
                toggleHasCursor: filterController.cursorIndex === filterController.indexForKey("toggle:" + sectionColumn.modelData.kind)
                onToggleHovered: filterController.cursorIndex = filterController.indexForKey("toggle:" + sectionColumn.modelData.kind)
                onToggleRequested: root.toggleSection(sectionColumn.modelData.kind)
                refreshing: statusProcess.running
                  || (sectionColumn.modelData.kind === "ci" && ciProcess.running)
                  || (sectionColumn.modelData.kind === "lint" && lintProcess.running)
                // The section's state sits in the heading; the refresh button retries whatever it needs.
                trailingControl: headingState
                onRefreshRequested: root.retry(sectionColumn.info.retry || sectionColumn.modelData.kind)

                Component {
                  id: headingState

                  Row {
                    spacing: Style.space(4)

                    Text {
                      anchors.verticalCenter: parent.verticalCenter
                      width: Math.min(implicitWidth, sectionHeading.width * 0.6)
                      text: root.stateIcon(sectionColumn.info.status) + root.summaryText(sectionColumn.modelData.kind)
                      textFormat: Text.PlainText
                      wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                      maximumLineCount: 2
                      elide: Text.ElideRight
                      horizontalAlignment: Text.AlignRight
                      color: root.stateColor(sectionColumn.modelData.kind)
                      font.family: root.contentFontFamily
                      font.pixelSize: Style.font.caption
                    }

                    PanelActionButton {
                      radius: height / 2
                      anchors.verticalCenter: parent.verticalCenter
                      visible: sectionColumn.modelData.kind === "lint"
                      enabled: root.ready && !lintProcess.running
                      iconText: "󰐊"
                      tooltipText: "Run every check on every file"
                      foreground: root.look.muted
                      fontFamily: root.contentFontFamily
                      onClicked: root.runChecks("")
                    }
                  }
                }
              }

              Repeater {
                id: rowRepeater
                model: root.sectionExpanded(sectionColumn.modelData.kind) ? sectionColumn.modelData.rows : []
                delegate: rowDelegate
              }
            }
          }

          Component {
            id: rowDelegate

            Item {
              id: rowItem
              required property var modelData
              required property int index
              property real indent: 0
              readonly property bool expanded: root.expandedKey === modelData.key
              readonly property var report: modelData.run ? root.reportFor(modelData.run) : null
              readonly property string tone: modelData.run ? root.runTone(modelData.run)
                : (modelData.check ? root.checkTone(modelData.check) : (modelData.thread ? "failed" : ""))
              readonly property bool hasCursor: filterController.cursorIndex === filterController.indexForKey(modelData.key)
              width: parent ? parent.width : contentColumn.width
              implicitHeight: Math.max(root.look.controlHeight + Style.space(8), rowColumn.implicitHeight + Style.space(16))

              CursorSurface {
                id: rowSurface
                x: rowItem.indent
                width: parent.width - rowItem.indent * 2
                height: parent.height
                radius: root.look.rowRadius
                hasCursor: rowItem.hasCursor
                foreground: root.contentForeground
                accent: rowItem.tone ? root.toneColor(rowItem.tone) : root.contentForeground
              }

              Rectangle {
                visible: rowItem.index > 0 && !rowItem.hasCursor
                x: rowItem.indent
                width: parent.width - rowItem.indent * 2
                height: 1
                color: root.look.line
              }

              MouseArea {
                anchors.fill: rowSurface
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: filterController.cursorIndex = filterController.indexForKey(rowItem.modelData.key)
                onClicked: root.activateEntry(rowItem.modelData)
              }

              Column {
                id: rowColumn
                x: rowItem.indent + Style.space(8)
                width: parent.width - rowItem.indent * 2 - Style.space(16)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(6)

                Item {
                  width: parent.width
                  implicitHeight: Math.max(textColumn.implicitHeight, rowActions.implicitHeight)

                  Text {
                    id: rowIcon
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    width: Style.space(22)
                    text: rowItem.modelData.icon || root.toneIcon(rowItem.tone)
                    color: rowItem.tone ? root.toneColor(rowItem.tone) : root.contentForeground
                    font.family: root.contentFontFamily
                    font.pixelSize: Style.font.icon
                    horizontalAlignment: Text.AlignHCenter
                  }

                  Column {
                    id: textColumn
                    anchors.left: rowIcon.right
                    anchors.leftMargin: Style.space(10)
                    anchors.right: rowActions.left
                    anchors.rightMargin: Style.space(10)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Style.space(2)

                    Text {
                      width: parent.width
                      text: rowItem.modelData.primaryText
                      textFormat: Text.PlainText
                      color: root.contentForeground
                      font.family: root.contentFontFamily
                      font.pixelSize: Style.font.body
                      elide: Text.ElideRight
                    }

                    Text {
                      width: parent.width
                      visible: text !== ""
                      text: rowItem.modelData.secondaryText || ""
                      textFormat: Text.PlainText
                      color: root.mutedColor
                      font.family: root.contentFontFamily
                      font.pixelSize: Style.font.caption
                      wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                      maximumLineCount: 3
                      elide: Text.ElideRight
                    }

                    Text {
                      width: parent.width
                      visible: root.actionKey === rowItem.modelData.key && (actionProcess.running || root.actionError !== "")
                      text: actionProcess.running ? "Working…" : root.actionError
                      textFormat: Text.PlainText
                      color: actionProcess.running ? root.mutedColor : root.urgentColor
                      font.family: root.contentFontFamily
                      font.pixelSize: Style.font.caption
                      wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                    }
                  }

                  Row {
                    id: rowActions
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Style.space(4)

                    PanelActionButton {
                      radius: height / 2
                      visible: !!rowItem.modelData.check
                      enabled: root.ready && !lintProcess.running
                      iconText: rowItem.modelData.check && root.checkRunning(rowItem.modelData.check.name) ? "󰦖" : "󰐊"
                      tooltipText: "Run " + (rowItem.modelData.check ? rowItem.modelData.check.name : "") + " on every file"
                      foreground: root.contentForeground
                      fontFamily: root.contentFontFamily
                      onClicked: root.runChecks(rowItem.modelData.check.name)
                    }

                    PanelActionButton {
                      radius: height / 2
                      visible: !!rowItem.modelData.run
                      enabled: !actionProcess.running
                      iconText: "󰖟"
                      tooltipText: "Open in the browser"
                      foreground: root.contentForeground
                      fontFamily: root.contentFontFamily
                      onClicked: root.runAction(["browser", "--run", String(rowItem.modelData.run.id)], false, rowItem.modelData.key)
                    }

                    PanelActionButton {
                      radius: height / 2
                      visible: !!rowItem.modelData.thread
                      iconText: "󰖟"
                      tooltipText: "Open the thread in the browser"
                      foreground: root.contentForeground
                      fontFamily: root.contentFontFamily
                      onClicked: Qt.openUrlExternally(rowItem.modelData.thread.url)
                    }

                    PanelActionButton {
                      radius: height / 2
                      visible: !!rowItem.modelData.run && rowItem.tone === "failed"
                      enabled: rowItem.report !== null
                      iconText: "󱚣"
                      tooltipText: "Fix this run in a new agent"
                      foreground: root.contentForeground
                      fontFamily: root.contentFontFamily
                      onClicked: root.showAgentPicker("ci", false, rowItem.modelData.run.id)
                    }
                  }
                }

                Column {
                  visible: rowItem.expanded
                  width: parent.width
                  leftPadding: Style.space(32)
                  spacing: Style.space(4)

                  Text {
                    visible: !!rowItem.modelData.run && rowItem.tone !== "failed"
                    text: "Only failed runs have logs here"
                    color: root.mutedColor
                    font.family: root.contentFontFamily
                    font.pixelSize: Style.font.caption
                  }

                  Repeater {
                    model: rowItem.expanded && rowItem.report ? rowItem.report.jobs : []

                    Text {
                      required property var modelData
                      width: parent.width - Style.space(32)
                      text: modelData.name + (modelData.failedSteps.length
                        ? " · " + modelData.failedSteps.map(function(step) { return step.name }).join(", ") : "")
                      textFormat: Text.PlainText
                      color: root.urgentColor
                      font.family: root.contentFontFamily
                      font.pixelSize: Style.font.caption
                      wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                    }
                  }

                  OutputView {
                    visible: rowItem.expanded && text !== ""
                    width: parent.width - Style.space(32)
                    text: rowItem.modelData.check
                      ? (rowItem.modelData.check.status === "timedOut" ? "Timed out" : rowItem.modelData.check.output)
                      : rowItem.modelData.thread
                        ? rowItem.modelData.thread.comments.map(function(comment) {
                            return comment.author + ":\n" + comment.body
                          }).join("\n\n")
                        : (rowItem.report ? (rowItem.report.logs || "Saved to " + rowItem.report.logFile) : "")
                    foreground: root.contentForeground
                  }
                }
              }
            }
          }
        }
      }
    }
  }
}
