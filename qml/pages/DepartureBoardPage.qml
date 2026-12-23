import QtQuick 2.1
import Sailfish.Silica 1.0
import "../components"
import "../js/departures.js" as Departures
import "../js/favorites.js" as Favorites
import "../js/reittiopas.js" as Reittiopas

Page {
    id: board

    property var region
    property string routerName: region ? region.apiName : ""
    property var stops: []
    property int boardId: 0
    property string boardName: ""
    property bool selectedMode: false
    property bool selectedDirty: true
    property bool loading: false
    property bool invalidTime: false
    property bool storageFailed: false
    property bool singleFavorite: false
    property bool loaded: false
    property var failedStops: []
    property int generation: 0
    property var request: null
    property var requestTimedOut: null
    property var today: null
    property var chosenDate: null
    property int chosenHour: 0
    property int chosenMinute: 0
    readonly property bool ready: status === PageStatus.Active && Qt.application.active

    function cancelRequest() {
        ++generation
        timeout.stop()
        requestTimedOut = null
        if (request) {
            var pending = request
            request = null
            pending.abort()
        }
    }

    function updateToday() {
        var local = departureTime.localParts(Math.floor(Date.now() / 1000))
        today = new Date(local.year, local.month - 1, local.day, 12)
        if (!chosenDate) {
            chosenDate = today
            chosenHour = local.hour
            chosenMinute = local.minute
        }
    }

    function loadFavoriteState() {
        if (stops.length === 1) {
            try {
                singleFavorite = Departures.stopIndex(Favorites.favoriteStops(region.identifier), stops[0].gtfsId) !== -1
            } catch (error) {
                storageFailed = true
            }
        }
    }

    function toggleFavorite() {
        try {
            Favorites.setStopFavorite(region.identifier, stops[0], !singleFavorite)
            singleFavorite = !singleFavorite
            storageFailed = false
        } catch (error) {
            storageFailed = true
        }
    }

    function chooseStops() {
        var chooser = pageStack.push(Qt.resolvedUrl("StopChooserPage.qml"), {
            region: region, routerName: routerName, selectionOnly: true, selectedStops: stops.slice()
        })
        chooser.selectionAccepted.connect(function(selection) {
            if (boardId) {
                try {
                    if (!Favorites.saveDepartureBoard(region.identifier, boardId, boardName, selection)) {
                        storageFailed = true
                        return
                    }
                } catch (error) {
                    storageFailed = true
                    return
                }
            }
            storageFailed = false
            stops = selection
            selectionChanged()
        })
    }

    function saveBoard() {
        var names
        try {
            names = Favorites.departureBoards(region.identifier).map(function(item) {
                return item.name.toLowerCase()
            })
        } catch (error) {
            storageFailed = true
            return
        }
        var dialog = pageStack.push(Qt.resolvedUrl("BoardNameDialog.qml"), { existingNames: names })
        dialog.accepted.connect(function() {
            try {
                var id = Favorites.saveDepartureBoard(region.identifier, 0, dialog.boardName, stops)
                if (id) {
                    boardId = id
                    boardName = dialog.boardName
                }
                storageFailed = !id
            } catch (error) {
                storageFailed = true
            }
        })
    }

    function selectionChanged() {
        cancelRequest()
        selectedDirty = true
        invalidTime = false
        failedStops = []
        rows.clear()
        loaded = false
        loading = false
        if (ready)
            refresh()
    }

    function refresh() {
        if (!ready || !stops.length)
            return
        cancelRequest()
        updateToday()
        var start = selectedMode
                  ? departureTime.startTime(chosenDate.getFullYear(), chosenDate.getMonth() + 1,
                                            chosenDate.getDate(), chosenHour, chosenMinute)
                  : Math.floor(Date.now() / 1000)
        invalidTime = !isFinite(start)
        if (invalidTime) {
            selectedDirty = false
            return
        }

        loading = true
        failedStops = []
        var indices = []
        var results = []
        for (var index = 0; index < stops.length; ++index) {
            indices.push(index)
            results.push({rows: [], failed: false})
        }
        fetchBatch(indices, Departures.candidateCount, generation, start, results)
    }

    function fetchBatch(indices, count, currentGeneration, start, results) {
        var query = Departures.departureQuery(stops, indices, start, count)
        var complete = function(data, errors) {
            if (currentGeneration !== generation)
                return
            timeout.stop()
            requestTimedOut = null
            request = null

            var failedAliases = {}
            for (var error = 0; errors && error < errors.length; ++error) {
                var path = errors[error].path
                if (path && path.length)
                    failedAliases[path[0]] = true
            }

            var more = []
            for (var index = 0; index < indices.length; ++index) {
                var stopIndex = indices[index]
                var alias = "stop" + stopIndex
                var stop = data && data[alias]
                if (failedAliases[alias] || !stop || !Array.isArray(stop.stoptimesWithoutPatterns)) {
                    results[stopIndex].failed = true
                    continue
                }
                var departures = Departures.stopDepartures(stop, stops[stopIndex], stopIndex, start)
                results[stopIndex].rows = departures
                if (stop.stoptimesWithoutPatterns.length >= count && departures.length < Departures.departureLimit)
                    more.push(stopIndex)
            }
            if (more.length)
                fetchBatch(more, count * 2, currentGeneration, start, results)
            else
                showResults(results)
        }

        requestTimedOut = function() {
            cancelRequest()
            for (var index = 0; index < indices.length; ++index)
                results[indices[index]].failed = true
            showResults(results)
        }
        timeout.restart()
        request = Reittiopas.routingRequest(routerName, "StopDepartures", query.query, query.variables, complete)
    }

    function showResults(results) {
        var perStop = []
        var failures = []
        for (var index = 0; index < results.length; ++index) {
            perStop.push(results[index].rows)
            if (results[index].failed)
                failures.push(Departures.stopLabel(stops[index]))
        }
        var departures = Departures.mergeDepartures(perStop)
        rows.clear()
        for (var row = 0; row < departures.length; ++row) {
            var departure = departures[row]
            departure.displayTime = departureTime.clock(departure.timestamp)
            rows.append(departure)
        }
        failedStops = failures
        loaded = true
        loading = false
        selectedDirty = false
    }

    onReadyChanged: {
        if (ready) {
            updateToday()
            loadFavoriteState()
            if (!selectedMode || selectedDirty)
                refresh()
        } else {
            if (loading)
                selectedDirty = true
            loading = false
            cancelRequest()
        }
    }

    Component.onDestruction: cancelRequest()

    Timer {
        interval: 30000
        repeat: true
        running: board.ready && !board.selectedMode
        onTriggered: {
            if (!board.loading)
                board.refresh()
        }
    }

    Timer {
        id: timeout
        interval: 15000
        onTriggered: {
            if (board.requestTimedOut)
                board.requestTimedOut()
        }
    }

    ListModel { id: rows }

    SilicaListView {
        anchors.fill: parent
        model: rows
        clip: true

        PullDownMenu {
            MenuItem {
                text: qsTr("Choose stops")
                onClicked: board.chooseStops()
            }

            MenuItem {
                visible: !board.boardId
                text: qsTr("Save board")
                onClicked: board.saveBoard()
            }

            MenuItem {
                visible: board.stops.length === 1
                text: board.singleFavorite ? qsTr("Remove from favorite stops") : qsTr("Add to favorite stops")
                onClicked: board.toggleFavorite()
            }
        }

        header: Column {
            width: parent.width
            spacing: Theme.paddingSmall

            PageHeader {
                title: board.boardName || (board.stops.length === 1 ? board.stops[0].name : qsTr("Departures"))
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                wrapMode: Text.Wrap
                color: Theme.secondaryColor
                visible: text.length > 0
                text: board.stops.length === 1 && !board.boardName
                      ? Departures.stopDetails(board.stops[0])
                      : board.stops.map(Departures.stopLabel).join(", ")
            }

            ComboBox {
                width: parent.width
                currentIndex: board.selectedMode ? 1 : 0
                menu: ContextMenu {
                    MenuItem { text: qsTr("Next departures") }
                    MenuItem { text: qsTr("Departures from") }
                }
                onCurrentIndexChanged: {
                    var selected = currentIndex === 1
                    if (board.selectedMode !== selected) {
                        board.selectedMode = selected
                        board.selectionChanged()
                    }
                }
            }

            Row {
                x: Theme.horizontalPageMargin
                spacing: Theme.paddingLarge
                visible: board.selectedMode && board.chosenDate !== null

                DateButton {
                    height: Theme.itemSizeSmall
                    storedDate: board.chosenDate || new Date()
                    referenceDate: board.today
                    onDateChanged: {
                        board.chosenDate = newDate
                        board.selectionChanged()
                    }
                }

                TimeButton {
                    height: Theme.itemSizeSmall
                    pickerHour: board.chosenHour
                    pickerMinute: board.chosenMinute
                    use24HourClock: true
                    text: (pickerHour < 10 ? "0" : "") + pickerHour + ":"
                          + (pickerMinute < 10 ? "0" : "") + pickerMinute
                    onClockChanged: {
                        board.chosenHour = hour
                        board.chosenMinute = minute
                        board.selectionChanged()
                    }
                }
            }

            BusyIndicator {
                anchors.horizontalCenter: parent.horizontalCenter
                size: BusyIndicatorSize.Medium
                running: board.loading && rows.count === 0
                visible: running
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                wrapMode: Text.Wrap
                color: Theme.secondaryColor
                visible: board.storageFailed
                text: qsTr("Couldn't update saved stops or boards")
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                wrapMode: Text.Wrap
                color: Theme.secondaryColor
                visible: board.invalidTime || board.failedStops.length > 0
                         || (board.loaded && !board.loading && rows.count === 0)
                text: board.invalidTime ? qsTr("This time is skipped when clocks change. Choose another time.")
                      : board.failedStops.length ? qsTr("Couldn't load departures for %1").arg(board.failedStops.join(", "))
                      : qsTr("No departures in this three-hour window")
            }

            Button {
                anchors.horizontalCenter: parent.horizontalCenter
                visible: board.failedStops.length > 0
                text: qsTr("Retry")
                onClicked: board.refresh()
            }
        }

        delegate: ListItem {
            id: departureRow
            contentHeight: board.stops.length > 1 || live ? Theme.itemSizeLarge : Theme.itemSizeMedium

            Row {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                y: (departureRow.contentHeight - height) / 2
                spacing: Theme.paddingMedium

                Column {
                    id: timeColumn
                    width: Math.max(clockLabel.implicitWidth, liveLabel.implicitWidth)

                    Label {
                        id: clockLabel
                        text: displayTime
                        color: Theme.highlightColor
                    }

                    Label {
                        id: liveLabel
                        visible: live
                        text: qsTr("Live")
                        font.pixelSize: Theme.fontSizeExtraSmall
                        color: Theme.secondaryColor
                    }
                }

                Column {
                    width: parent.width - timeColumn.width - parent.spacing

                    Label {
                        width: parent.width
                        text: line && destination ? qsTr("%1 · %2").arg(line).arg(destination) : line || destination
                        truncationMode: TruncationMode.Fade
                    }

                    Label {
                        width: parent.width
                        visible: board.stops.length > 1
                        text: boardingStop
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.secondaryColor
                        truncationMode: TruncationMode.Fade
                    }
                }
            }
        }

        VerticalScrollDecorator {}
    }
}
