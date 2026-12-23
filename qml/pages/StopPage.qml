/**********************************************************************
*
* This file is part of the JollaOpas, forked from Jopas originally
* forked from Meegopas.
* More information:
*
*   https://github.com/hsarkanen/JollaOpas
*   https://github.com/rasjani/Jopas
*   https://github.com/junousia/Meegopas
*
* Author: Heikki Sarkanen <heikki.sarkanen@gmail.com>
* Original author: Jukka Nousiainen <nousiaisenjukka@gmail.com>
* Other contributors:
*   Jani Mikkonen <jani.mikkonen@gmail.com>
*   Jonni Rainisto <jonni.rainisto@gmail.com>
*   Mohammed Sameer <msameer@foolab.org>
*   Clovis Scotti <scotti@ieee.org>
*   Benoit HERVIER <khertan@khertan.net>
*
* All assets contained within this project are copyrighted by their
* respectful authors.
*
* This program is free software: you can redistribute it and/or modify
* it under the terms of the GNU General Public License as published by
* the Free Software Foundation, either version 3 of the License, or
* (at your option) any later version.
*
* See full license at http://www.gnu.org/licenses/gpl-3.0.html
*
**********************************************************************/

import QtQuick 2.1
import QtPositioning 5.3
import Sailfish.Silica 1.0
import "../js/UIConstants.js" as UIConstants
import "../js/reittiopas.js" as Reittiopas
import "../components"

Page {
    id: stop_page
    property string leg_code: ""
    property int leg_index: 0
    property string regionId: ""
    property string routerName: ""
    property alias position: position
    backNavigation: !appWindow.mapVisible ? true : appWindow.followMode ? true : false
    state: appWindow.mapVisible ? "map" : "normal"

    onStateChanged: {
        if(state == "map") {
            map_loader.sourceComponent = map_component
        }
    }

    Component.onCompleted: {
        dumpStops(leg_index, stopModel)

        if(appWindow.mapVisible)
            map_loader.sourceComponent = map_component
    }

    function dumpStops(index, model) {
        var itinerary = appWindow.itinerariesModel.get(appWindow.itinerariesIndex)
        regionId = itinerary.regionId || ""
        routerName = itinerary.routerName || ""
        var legdata = itinerary.legs.get(index)
        var stop = {
            "name" : legdata.from.name,
            "shortCode" : legdata.from.shortCode,
            "stopId" : legdata.from.stopId || "",
            "platformCode" : legdata.from.platformCode || "",
            "latitude" : legdata.from.latitude,
            "longitude" : legdata.from.longitude,
            "arrTime" : 0,
            "depTime" : 0,
            "time_diff": 0
        }
        model.append(stop)
        var countOfLocations = legdata.locs.count;
        for (var locindex = 0; locindex < countOfLocations; ++locindex) {
            var locdata = legdata.locs.get(locindex)
            model.append({
                name: locdata.name, shortCode: locdata.shortCode, stopId: locdata.stopId || "",
                platformCode: locdata.platformCode || "", latitude: locdata.latitude,
                longitude: locdata.longitude, arrTime: locdata.arrTime,
                depTime: locdata.depTime, time_diff: locdata.time_diff
            })
        }
        stop.name = legdata.to.name
        stop.shortCode = legdata.to.shortCode
        stop.stopId = legdata.to.stopId || ""
        stop.platformCode = legdata.to.platformCode || ""
        stop.latitude = legdata.to.latitude
        stop.longitude = legdata.to.longitude
        model.append(stop)

        model.done = true
    }

/*
// TODO:
    ToolBarLayout {
        id: stopTools
        ToolIcon { iconId: "toolbar-back"; onClicked: {
                menu.close()
                appWindow.mapVisible = false
                pageStack.pop()
            }
        }
        ToolButtonRow {
            ToolButton {
                id: mapButton
                text: qsTr("Map")
                checkable: true
                onClicked: {
                    appWindow.mapVisible = appWindow.mapVisible? false : true
                }
                Binding { target: mapButton; property: "checked"; value: appWindow.mapVisible }
            }
        }
        ToolIcon { platformIconId: "toolbar-view-menu";
             anchors.right: parent===undefined ? undefined : parent.right
             onClicked: (menu.status == DialogStatus.Closed) ? menu.open() : menu.close()
        }
    }
*/
    PositionSource {
        id: position
        updateInterval: 500
        active: Qt.application.active
    }

    ListModel {
        id: stopModel
        property bool done: false // used by reittiopas.js
    }

    SilicaListView {
        id: routeList
        clip: true
        anchors.top: parent.top
        height: parent.height/2 // TODO:
        width: parent.width
        model: stopModel
        // TODO: I have no idea what is going on but I really cannot understand why currentIndex
        // is not working :/
        property int currentStop: -1
        delegate: StopDelegate {
            highlight: routeList.currentStop == index
            onDeparturesRequested: {
                pageStack.push(Qt.resolvedUrl("DepartureBoardPage.qml"), {
                    region: regions.getRegion(stop_page.regionId),
                    routerName: stop_page.routerName,
                    stops: [stop]
                })
            }
            onNear: {
                routeList.currentStop = index
            }
        }

        interactive: !busyIndicator.running
        highlightFollowsCurrentItem: true
        currentIndex: -1
        header: PageHeader {
            title: leg_code ? qsTr("Stops for line") + " " + leg_code : qsTr("Walking route")
        }
        VerticalScrollDecorator {}
    }

    Rectangle {
        id: map
        property alias map_loader : map_loader
        anchors.top: routeList.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        height: parent.height/2
        width: parent.width
        color: Theme.secondaryColor

        Loader {
            id: map_loader
            anchors.fill: parent
            onLoaded: {
                map_loader.item.initialize(false)

                // go to first stop
                map.map_loader.item.flickable_map.panToLatLong(stopModel.get(0).latitude,
                                                               stopModel.get(0).longitude)
            }
        }
    }

    Component {
        id: map_component
        MapElement {
            liveMapVisible: stop_page.status === PageStatus.Active && stop_page.state === "map"
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.fill: parent
            MapButton {
                anchors.top: parent.top
                anchors.right: parent.right
                source: "image://theme/icon-m-close"
                onClicked: {
                    appWindow.mapVisible = false
                }
            }
        }
    }

    states: [
        State {
            name: "map"
            PropertyChanges { target: map; opacity: 1.0 }
            PropertyChanges { target: routeList; height: parent.height/2 }
        },
        State {
            name: "normal"
            PropertyChanges { target: map; opacity: 0.0 }
            PropertyChanges { target: routeList; height: parent.height }
        }
    ]
    transitions: Transition {
        NumberAnimation { properties: "height"; duration: 500; easing.type: Easing.OutCubic }
        NumberAnimation { properties: "opacity"; duration: 500; }
    }

    BusyIndicator {
        id: busyIndicator
        running: !stopModel.done
        size: BusyIndicatorSize.Large
        anchors.centerIn: parent
    }
}
