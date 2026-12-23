import QtQuick 2.1
import Sailfish.Silica 1.0
import "../js/departures.js" as Departures
import "../js/favorites.js" as Favorites
import "../js/reittiopas.js" as Reittiopas

Page {
    id: chooser

    property var region
    property string routerName: region ? region.apiName : ""
    property bool selectionOnly: false
    property bool selecting: selectionOnly
    property var selectedStops: []
    property var favoriteStops: []
    property var savedBoards: []
    property var matches: []
    property string searchTerm: ""
    property bool searchLoading: false
    property bool searchFailed: false
    property bool storageFailed: false
    property bool searchPending: false
    property int searchGeneration: 0
    property var searchRequest: null
    readonly property bool ready: status === PageStatus.Active && Qt.application.active

    signal selectionAccepted(var stops)

    function cancelSearch() {
        ++searchGeneration
        debounce.stop()
        timeout.stop()
        if (searchRequest) {
            var request = searchRequest
            searchRequest = null
            request.abort()
        }
    }

    function searchEdited(term) {
        term = term.trim()
        if (term === searchTerm)
            return

        cancelSearch()
        var refreshRows = !searchTerm || !term || matches.length > 0
        searchTerm = term
        matches = []
        searchFailed = false
        searchPending = searchTerm.length > 0
        searchLoading = false
        if (refreshRows)
            rebuildRows()
        if (ready && searchPending)
            debounce.restart()
    }

    function searchStops() {
        cancelSearch()
        if (!ready || !searchTerm)
            return
        var generation = searchGeneration
        searchLoading = true
        searchFailed = false
        searchPending = true
        timeout.restart()
        searchRequest = Reittiopas.routingRequest(routerName, "SearchStops",
            "query SearchStops($name: String!) { stops(name: $name) { gtfsId name code platformCode lat lon } }",
            {name: searchTerm}, function(data, errors) {
                if (generation !== searchGeneration)
                    return
                timeout.stop()
                searchRequest = null
                searchLoading = false
                searchPending = false
                searchFailed = !data || !Array.isArray(data.stops) || Boolean(errors && errors.length)
                matches = searchFailed ? [] : Departures.searchResults(data.stops, region)
                rebuildRows()
            })
    }

    function reloadFavorites() {
        try {
            favoriteStops = Favorites.favoriteStops(region.identifier)
            savedBoards = Favorites.departureBoards(region.identifier)
        } catch (error) {
            storageFailed = true
        }
        rebuildRows()
    }

    function appendStop(stop, kind) {
        results.append({
            kind: kind, title: stop.name, detail: Departures.stopDetails(stop) || stop.gtfsId, stopId: stop.gtfsId,
            stopCode: stop.code || "", platform: stop.platformCode || "", boardIndex: -1
        })
    }

    function appendSection(title) {
        results.append({
            kind: "section", title: title, detail: "", stopId: "",
            stopCode: "", platform: "", boardIndex: -1
        })
    }

    function rebuildRows() {
        results.clear()
        if (selecting && selectedStops.length) {
            appendSection(qsTr("Selected stops"))
            for (var selected = 0; selected < selectedStops.length; ++selected)
                appendStop(selectedStops[selected], "selected")
        }
        if (searchTerm) {
            for (var match = 0; match < matches.length; ++match)
                appendStop(matches[match], "stop")
            return
        }
        if (!selecting && savedBoards.length) {
            appendSection(qsTr("Saved boards"))
            for (var index = 0; index < savedBoards.length; ++index) {
                var board = savedBoards[index]
                results.append({
                    kind: "board", title: board.name, stopId: "", stopCode: "", platform: "",
                    detail: board.stops.map(Departures.stopLabel).join(", "), boardIndex: index
                })
            }
        }
        if (favoriteStops.length) {
            appendSection(qsTr("Favorite stops"))
            for (var favorite = 0; favorite < favoriteStops.length; ++favorite)
                appendStop(favoriteStops[favorite], "stop")
        }
    }

    function openBoard(stops, id, name) {
        pageStack.push(Qt.resolvedUrl("DepartureBoardPage.qml"), {
            region: region, routerName: routerName, stops: stops, boardId: id || 0, boardName: name || ""
        })
    }

    function toggleSelection(stop) {
        var index = Departures.stopIndex(selectedStops, stop.gtfsId)
        var selection = selectedStops.slice()
        if (index !== -1)
            selection.splice(index, 1)
        else if (selection.length < Departures.stopLimit)
            selection.push(stop)
        selectedStops = selection
        rebuildRows()
    }

    function toggleFavorite(stop) {
        try {
            Favorites.setStopFavorite(region.identifier, stop,
                                      Departures.stopIndex(favoriteStops, stop.gtfsId) === -1)
            storageFailed = false
            reloadFavorites()
        } catch (error) {
            storageFailed = true
        }
    }

    function renameBoard(board) {
        var names = savedBoards.filter(function(other) { return other.id !== board.id })
                              .map(function(other) { return other.name.toLowerCase() })
        var dialog = pageStack.push(Qt.resolvedUrl("BoardNameDialog.qml"), {
            initialName: board.name, existingNames: names
        })
        dialog.accepted.connect(function() {
            try {
                storageFailed = !Favorites.saveDepartureBoard(region.identifier, board.id, dialog.boardName, board.stops)
            } catch (error) {
                storageFailed = true
            }
        })
    }

    function removeBoard(board) {
        try {
            Favorites.deleteDepartureBoard(region.identifier, board.id)
            storageFailed = false
            reloadFavorites()
        } catch (error) {
            storageFailed = true
        }
    }

    onReadyChanged: {
        if (ready) {
            reloadFavorites()
            if (searchPending)
                debounce.restart()
        } else {
            cancelSearch()
            searchLoading = false
        }
    }

    Component.onDestruction: cancelSearch()

    Timer {
        id: debounce
        interval: 1200
        onTriggered: chooser.searchStops()
    }

    Timer {
        id: timeout
        interval: 15000
        onTriggered: {
            chooser.cancelSearch()
            chooser.searchLoading = false
            chooser.searchPending = false
            chooser.searchFailed = true
        }
    }

    ListModel { id: results }

    Column {
        id: searchHeader
        width: parent.width
        spacing: Theme.paddingSmall

        PageHeader {
            title: chooser.selecting ? qsTr("Choose stops") : qsTr("Find a stop")
        }

        SearchField {
            width: parent.width
            placeholderText: qsTr("Search stop names")
            onTextChanged: chooser.searchEdited(text)
            EnterKey.onClicked: {
                if (debounce.running || chooser.searchFailed)
                    chooser.searchStops()
            }
        }
    }

    SilicaListView {
        anchors.top: searchHeader.bottom
        anchors.bottom: parent.bottom
        width: parent.width
        model: results
        clip: true

        PullDownMenu {
            MenuItem {
                visible: chooser.selecting && !chooser.selectionOnly
                text: qsTr("Cancel selection")
                onClicked: {
                    chooser.selecting = false
                    chooser.selectedStops = []
                    chooser.rebuildRows()
                }
            }
        }

        header: Column {
            width: parent.width
            spacing: Theme.paddingSmall

            Button {
                anchors.horizontalCenter: parent.horizontalCenter
                text: chooser.selecting
                      ? (chooser.selectionOnly ? qsTr("Apply (%1)") : qsTr("Show departures (%1)"))
                            .arg(chooser.selectedStops.length)
                      : qsTr("Select stops")
                enabled: !chooser.selecting || chooser.selectedStops.length > 0
                onClicked: {
                    if (!chooser.selecting) {
                        chooser.selecting = true
                        chooser.rebuildRows()
                    } else if (chooser.selectionOnly) {
                        chooser.selectionAccepted(chooser.selectedStops)
                        pageStack.pop()
                    } else {
                        chooser.openBoard(chooser.selectedStops)
                    }
                }
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                wrapMode: Text.Wrap
                color: Theme.secondaryColor
                visible: chooser.selecting && chooser.selectedStops.length === Departures.stopLimit
                text: qsTr("You can choose up to %1 stops").arg(Departures.stopLimit)
            }

            BusyIndicator {
                anchors.horizontalCenter: parent.horizontalCenter
                size: BusyIndicatorSize.Medium
                running: chooser.searchLoading
                visible: running
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                wrapMode: Text.Wrap
                color: Theme.secondaryColor
                visible: chooser.storageFailed || chooser.searchFailed
                         || (chooser.searchTerm.length > 0 && !chooser.searchPending && !chooser.matches.length)
                text: chooser.storageFailed ? qsTr("Couldn't update saved stops or boards")
                      : chooser.searchFailed ? qsTr("Couldn't search for stops") : qsTr("No matching stops")
            }

            Button {
                anchors.horizontalCenter: parent.horizontalCenter
                text: qsTr("Retry")
                visible: chooser.searchFailed
                onClicked: chooser.searchStops()
            }
        }

        delegate: ListItem {
            id: entry

            readonly property bool checked: chooser.selecting && stopId.length > 0
                                            && Departures.stopIndex(chooser.selectedStops, stopId) !== -1
            contentHeight: kind === "section" ? Theme.itemSizeExtraSmall : Theme.itemSizeMedium
            enabled: kind !== "section"
            menu: kind === "board" ? boardMenu : (stopId ? stopMenu : null)

            function stop() {
                return {gtfsId: stopId, name: title, code: stopCode, platformCode: platform}
            }

            onClicked: {
                if (kind === "board") {
                    var board = chooser.savedBoards[boardIndex]
                    chooser.openBoard(board.stops, board.id, board.name)
                } else if (chooser.selecting) {
                    chooser.toggleSelection(entry.stop())
                } else {
                    chooser.openBoard([entry.stop()])
                }
            }

            SectionHeader {
                visible: kind === "section"
                text: title
            }

            Column {
                visible: kind !== "section"
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x - (selectedMark.visible ? selectedMark.width + Theme.paddingMedium : 0)
                y: (entry.contentHeight - height) / 2

                Label {
                    width: parent.width
                    text: title
                    truncationMode: TruncationMode.Fade
                    color: entry.highlighted ? Theme.highlightColor : Theme.primaryColor
                }

                Label {
                    visible: detail.length > 0
                    width: parent.width
                    text: detail
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.secondaryColor
                    truncationMode: TruncationMode.Fade
                }
            }

            Label {
                id: selectedMark
                anchors.right: parent.right
                anchors.rightMargin: Theme.horizontalPageMargin
                y: (entry.contentHeight - height) / 2
                visible: entry.checked
                text: "✓"
                color: Theme.highlightColor
            }

            Component {
                id: stopMenu
                ContextMenu {
                    MenuItem {
                        text: Departures.stopIndex(chooser.favoriteStops, stopId) === -1
                              ? qsTr("Add to favorite stops") : qsTr("Remove from favorite stops")
                        onClicked: chooser.toggleFavorite(entry.stop())
                    }
                }
            }

            Component {
                id: boardMenu
                ContextMenu {
                    MenuItem {
                        text: qsTr("Rename")
                        onClicked: chooser.renameBoard(chooser.savedBoards[boardIndex])
                    }
                    MenuItem {
                        text: qsTr("Remove")
                        onClicked: {
                            var board = chooser.savedBoards[boardIndex]
                            entry.remorseAction(qsTr("Removing board"), function() { chooser.removeBoard(board) })
                        }
                    }
                }
            }
        }

        VerticalScrollDecorator {}
    }
}
