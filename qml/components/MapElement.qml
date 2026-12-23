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
import QtQml.Models 2.1
import QtLocation 5.0
import QtPositioning 5.3
import MqttClient 1.0
import "../js/sirilive.js" as Sirilive
import "../js/livevehicles.js" as LiveVehicles
import "../js/vehicleheading.js" as VehicleHeading
import "../js/UIConstants.js" as UIConstants
import "../js/helper.js" as Helper
import "../js/theme.js" as Theme

Item {
    id: map_element
    property bool positioningActive : true
    property alias flickable_map : flickable_map
    property bool liveMapVisible: false
    property bool liveInitialized: false
    property string liveRegion: ""
    property var liveSources: LiveVehicles.sourceRoutes([], "")
    property var streamTimestamps: ({})
    property var loggedSources: Object.create(null)
    property real lastPositionAt: 0
    property real liveClock: 0
    property var siriRequest: null
    property int siriGeneration: 0
    readonly property bool liveActive: liveInitialized && liveMapVisible && visible && Qt.application.active

    MqttClient {
        id: hfpClient
        hostname: "mqtt.hsl.fi"
        filters: map_element.liveSources.hfp
        active: map_element.liveActive
        onMessageReceived: map_element.receiveMqttPositions(topic, payload)
    }

    MqttClient {
        id: regionalClient
        hostname: "mqtt.digitransit.fi"
        filters: map_element.liveSources.regional
        active: map_element.liveActive
        onMessageReceived: map_element.receiveMqttPositions(topic, payload)
    }

    onLiveActiveChanged: {
        if (liveActive) {
            liveClock = Date.now() / 1000
            requestSiriPositions()
        } else {
            cancelSiriRequest()
            vehicleModel.clear()
            vehicleModel.vehicleHeadingHistory = ({})
            streamTimestamps = ({})
            loggedSources = Object.create(null)
            lastPositionAt = 0
        }
    }

    Component.onDestruction: cancelSiriRequest()

    function receiveMqttPositions(topic, payload) {
        if (!liveActive)
            return
        var positions = vehiclePositionDecoder.decode(topic, payload)
        var now = Date.now() / 1000
        for (var index = 0; index < positions.length; ++index) {
            var position = positions[index]
            var route = liveSources.routes[LiveVehicles.streamRouteKey(position.feed, position.route)]
            if (route)
                applyVehiclePosition(position, route, now)
        }
    }

    function cancelSiriRequest() {
        ++siriGeneration
        siriTimeout.stop()
        if (siriRequest) {
            var pending = siriRequest
            siriRequest = null
            pending.abort()
        }
    }

    function requestSiriPositions() {
        if (!liveActive || siriRequest)
            return
        var now = Date.now() / 1000
        var missingStream = liveSources.fallback.some(function(route) {
            return !LiveVehicles.isFresh(streamTimestamps[route.key], now)
        })
        if (!missingStream)
            return

        var generation = ++siriGeneration
        siriTimeout.restart()
        siriRequest = Sirilive.requestPositions(liveRegion, function(positions) {
            if (generation !== siriGeneration || !liveActive)
                return
            siriTimeout.stop()
            siriRequest = null
            var receivedAt = Date.now() / 1000
            for (var index = 0; index < positions.length; ++index) {
                var position = positions[index]
                var route = LiveVehicles.legacyRoute(liveSources.fallback, position.mode, position.code)
                if (route && !LiveVehicles.isFresh(streamTimestamps[route.key], receivedAt))
                    applyVehiclePosition(position, route, receivedAt)
            }
        })
    }

    function applyVehiclePosition(position, route, now) {
        var index = -1
        var id = VehicleHeading.key([position.source, position.feed, position.id])
        for (var rowIndex = 0; rowIndex < vehicleModel.count; ++rowIndex) {
            if (vehicleModel.get(rowIndex).modelUniqueId === id) {
                index = rowIndex
                break
            }
        }
        var previousTime = index >= 0 ? vehicleModel.get(index).modelTime : undefined
        var row = LiveVehicles.positionRow(position, route, now, vehicleModel.vehicleHeadingHistory,
                                            previousTime, Theme.theme.general.TRANSPORT_COLORS)
        if (!row)
            return

        if (index >= 0)
            vehicleModel.set(index, row)
        else
            vehicleModel.append(row)
        lastPositionAt = Math.max(lastPositionAt, Math.min(row.modelTime, now))
        var source = position.source + " (" + position.feed + ")"
        if (loggedSources[route.key] !== source) {
            loggedSources[route.key] = source
            console.debug("Live vehicles " + route.key + " via " + source)
        }

        if (position.source !== "siri" && liveSources.fallback.length) {
            streamTimestamps[route.key] = Math.max(Math.min(row.modelTime, now), streamTimestamps[route.key] || 0)
            for (var staleIndex = vehicleModel.count - 1; staleIndex >= 0; --staleIndex) {
                var candidate = vehicleModel.get(staleIndex)
                if (candidate.modelSource === "siri" && candidate.modelRoute === route.key)
                    vehicleModel.remove(staleIndex)
            }
        }
    }

    function next_station() {
        flickable_map.panToCoordinate(Helper.next_station())
    }

    function previous_station() {
        flickable_map.panToCoordinate(Helper.previous_station())
    }

    function first_station() {
        flickable_map.panToCoordinate(Helper.first_station())
    }

    function removeAll() {
        flickable_map.map.removeMapObject(root_group)
    }

    ListModel {
        id: stationModel
    }

    ListModel {
        id: stationTextModel
    }

    ListModel {
        id: stopModel
    }

    ListModel {
        id: vehicleModel
        property var vehicleHeadingHistory: ({})
    }

    Timer {
        interval: 1000
        repeat: true
        running: map_element.liveActive
        onTriggered: {
            var now = Date.now() / 1000
            map_element.liveClock = now
            for (var index = vehicleModel.count - 1; index >= 0; --index) {
                if (vehicleModel.get(index).modelExpiresAt <= now)
                    vehicleModel.remove(index)
            }
            VehicleHeading.prune(vehicleModel.vehicleHeadingHistory, now)
        }
    }

    Timer {
        interval: 3000
        repeat: true
        running: map_element.liveActive && map_element.liveSources.fallback.length > 0
        onTriggered: map_element.requestSiriPositions()
    }

    Timer {
        id: siriTimeout
        interval: 10000
        onTriggered: map_element.cancelSiriRequest()
    }

    FlickableMap {
        id: flickable_map
        property alias start_point: startPoint
        property alias end_point: endPoint

        anchors.fill: parent

        // TODO: ?
        MapItemView {
            id: stationView
            model: stationModel
            delegate: MapQuickItem {
                coordinate: QtPositioning.coordinate(lat, lng)
                sourceItem: Image {
                    smooth: true
                    height: 30
                    width: 30
                    source: "qrc:/images/stop.png"
                }
                anchorPoint.y: sourceItem.height / 2
                anchorPoint.x: sourceItem.width / 2
                z: 45
            }
        }

        // TODO: ?
        MapItemView {
            id: stationTextView
            model: stationTextModel
            delegate: MapQuickItem {
                coordinate: QtPositioning.coordinate(lat, lng)
                sourceItem: Text {
                    // TODO: width and height?
                    font.pixelSize: UIConstants.FONT_LARGE * appWindow.scalingFactor
                    text: name
                }
                anchorPoint.y: sourceItem.height / 2
                anchorPoint.x: sourceItem.width / 2
                z: 48
            }
        }

        // This is the yellow squares representing stops
        MapItemView {
            id: stopView
            model: stopModel
            delegate: MapQuickItem {
                coordinate: QtPositioning.coordinate(lat, lng)
                sourceItem: Image {
                    smooth: true
                    height: 20
                    width: 20
                    source: "qrc:/images/station.png"
                }

                anchorPoint.y: sourceItem.height / 2
                anchorPoint.x: sourceItem.width / 2
                z: 45
            }
        }

        // Older Qt Location versions can miss role changes in MapItemView.
        Instantiator {
            model: vehicleModel
            onObjectAdded: flickable_map.addMapItem(object)
            onObjectRemoved: flickable_map.removeMapItem(object)

            delegate: MapQuickItem {
                coordinate: QtPositioning.coordinate(modelLatitude, modelLongitude)
                sourceItem:
                    Rectangle {
                    color: modelColor
                    radius: width * 0.5
                    border.color: 'black'
                    border.width: 2
                    width: 50
                    height: 50
                    Text {
                        id: lineCodeText
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: modelHasSpeed ? -8 : 0
                        font.pixelSize: 20
                        font.bold: true
                        text: modelCode
                    }
                    Text {
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: 8
                        text: qsTr("%1 km/h").arg(modelSpeed)
                        visible: modelHasSpeed
                        font.pixelSize: 12
                        font.bold: true
                    }

                    Image {
                        source: "qrc:/images/bearing_indicator.png"
                        height: 10
                        width: 20
                        visible: modelHasBearing
                        x: 15; y: -7.5
                        transform: Rotation {
                            origin.x: 10; origin.y: 32.5;
                            angle: modelBearing
                        }
                    }
                }

                anchorPoint.y: sourceItem.height / 2
                anchorPoint.x: sourceItem.width / 2
                z: 48
            }
        }

        // Trip start
        MapQuickItem {
            id: startPoint
            sourceItem: Image {
                smooth: true
                source: "qrc:/images/start.png"
                height: 50
                width: 50
            }

            anchorPoint.y: sourceItem.height - 5
            anchorPoint.x: sourceItem.width / 2
            z: 50
        }

        // Trip end
        MapQuickItem {
            id: endPoint
            sourceItem: Image {
                smooth: true
                source: "qrc:/images/finish.png"
                height: 50
                width: 50
            }

            anchorPoint.y: sourceItem.height - 5
            anchorPoint.x: sourceItem.width / 2
            z: 50
        }

        MapQuickItem {
            id: timeStamp
            anchors.bottom: parent.bottom
            anchors.right: parent.right
            z: 100
            visible: timeStampText.text.length > 0

            sourceItem:
                Rectangle {
                height: timeStampText.height
                width: timeStampText.width
                color: "grey"
                radius: 10
                opacity: 0.7
                Text {
                    id: timeStampText
                    anchors.centerIn: parent
                    font.bold: true
                    text: {
                        if (!map_element.liveActive)
                            return ""
                        if (map_element.liveSources.unsupported) {
                            if (map_element.liveSources.hfp.length || map_element.liveSources.regional.length
                                    || map_element.liveSources.fallback.length)
                                return qsTr("Live positions unavailable for some routes")
                            return qsTr("Live vehicle positions unavailable")
                        }
                        var age = map_element.liveClock - map_element.lastPositionAt
                        return age < LiveVehicles.expirySeconds
                               ? qsTr(" Updated ") + Math.max(0, Math.round(age)) + qsTr(" s ago ")
                               : ""
                    }
                }
            }
        }

        MouseArea {
            anchors.fill: parent
            onPressAndHold: flickable_map.panToCoordinate(current_position.coordinate)
            onDoubleClicked: flickable_map.zoomLevel += 1
        }
    }

    // Route
    Component {
        id: polyline_component

        MapPolyline {
            line.width: 8 * appWindow.scalingFactor
            z: 30
            smooth: true
        }
    }

    PositionSource {
        id: positionSource
        updateInterval: 200
        active: Qt.application.active
        onPositionChanged: {
            if(appWindow.followMode) {
                flickable_map.panToCoordinate(current_position.coordinate)
            }
        }
    }

    Connections {
        target: appWindow
        onFollowModeEnabled: {
            flickable_map.panToCoordinate(positionSource.position.coordinate)
        }
    }

    Binding {
        target: current_position
        property: "coordinate"
        value: positionSource.position.coordinate
    }

    MapQuickItem {
        id: current_position
        sourceItem: Image {
            smooth: true
            source: "qrc:/images/position.png"
            width: 30
            height: 30
        }

        visible: positionSource.position.latitudeValid && positionSource.position.longitudeValid && positionSource.position.horizontalAccuracy > 0 && positionSource.position.horizontalAccuracy < 100
        anchorPoint.y: sourceItem.height / 2
        anchorPoint.x: sourceItem.width / 2
        z: 51

        Behavior on coordinate {
            CoordinateAnimation {
                duration: 500
                easing.type: Easing.Linear
            }
        }
    }

    Component {
        id: coord_component

        Location {
            id: coord
        }
    }

    Component {
        id: stop

        MapQuickItem {
            id: stop_circle
            sourceItem: Image {
                smooth: true
                source: "qrc:/images/station.png"
                height: 20 * appWindow.scalingFactor
                width: 20 * appWindow.scalingFactor
            }
            anchorPoint.y: sourceItem.height / 2
            anchorPoint.x: sourceItem.width / 2
            z: 45
        }
    }

    function initialize(multipleRoutes) {
        liveInitialized = false
        var liveLegs = []
        var itineraryIndex = multipleRoutes || appWindow.itinerariesIndex < 0 ? 0 : appWindow.itinerariesIndex
        liveRegion = appWindow.itinerariesModel.get(itineraryIndex).regionId || appWindow.currentApi
        console.debug("Itinerary map initializing for " + liveRegion)
        flickable_map.addMapItem(current_position)
        Helper.clear_objects()

        // Add startPoint to the map
        add_station2(appWindow.itinerariesModel.get(0).legs.get(0).from, appWindow.itinerariesModel.get(0).legs.get(0).from.name)
        flickable_map.start_point.coordinate.longitude =
                appWindow.itinerariesModel.get(0).legs.get(0).from.longitude
        flickable_map.start_point.coordinate.latitude =
                appWindow.itinerariesModel.get(0).legs.get(0).from.latitude

        // Add all the routes and vehicles to the map, ResultMapPage shows content for all the 5 routes,
        // last 4 with thinner line
        if (multipleRoutes === true) {
            var countOfRoutes = appWindow.itinerariesModel.count;
            for (var routeIndex = 0; routeIndex < countOfRoutes; ++routeIndex) {
                add_route_to_map(routeIndex, liveLegs)
            }
        }
        else if (appWindow.itinerariesIndex >= 0) {
                add_route_to_map(appWindow.itinerariesIndex, liveLegs)
        }

        // Add endPoint to the map
        var countOfLegs = appWindow.itinerariesModel.get(0).legs.count
        add_station2(appWindow.itinerariesModel.get(0).legs.get(countOfLegs - 1).to, appWindow.itinerariesModel.get(0).legs.get(countOfLegs - 1).to.name)
        flickable_map.end_point.coordinate.longitude =
                appWindow.itinerariesModel.get(0).legs.get(countOfLegs - 1).to.longitude
        flickable_map.end_point.coordinate.latitude =
                appWindow.itinerariesModel.get(0).legs.get(countOfLegs - 1).to.latitude
        liveSources = LiveVehicles.sourceRoutes(liveLegs, liveRegion)
        console.debug("Itinerary map initialized for " + liveRegion
                      + ", MQTT subscriptions "
                      + (liveSources.hfp.length + liveSources.regional.length))
        liveInitialized = true
    }

    function add_route_to_map(route_index, liveLegs) {
        var countOfLegs = appWindow.itinerariesModel.get(route_index).legs.count
        for (var legindex = 0; legindex < countOfLegs; ++legindex) {
            var legdata = appWindow.itinerariesModel.get(route_index).legs.get(legindex)
            var paths = []
            add_station2(legdata.to,
                         legdata.name)
            var coordinates = decodePolyline(legdata.polyline)

            for(var coordinateIndex = 0; coordinateIndex < coordinates.length; ++ coordinateIndex) {
                paths.push({"longitude": coordinates[coordinateIndex][1], "latitude": coordinates[coordinateIndex][0]})
            }

            var p = polyline_component.createObject(flickable_map)
            p.line.color =
                    Theme.theme['general'].TRANSPORT_COLORS[legdata.type]
            p.path = paths

            // Print all 4 later route options with thinner line
            if (route_index > 0) {
                p.line.width *= 0.5;
            }

            flickable_map.addMapItem(p)

            if (legdata.type !== "walk") {
                liveLegs.push({gtfsId: legdata.gtfsId || "", type: legdata.type, code: legdata.code || ""})
                var countOfStops = appWindow.itinerariesModel.get(route_index).legs.get(legindex).locs.count
                for(var stopindex = 0; stopindex < countOfStops; ++stopindex) {
                    var loc = legdata.locs.get(stopindex)
                    add_stop2(loc.latitude, loc.longitude)
                }
            }
        }
    }

    function add_station2(coord, name) {
        if (name != "") {
            // Append to name model
            stationModel.append({"lng": coord.longitude, "lat": coord.latitude, "name": name})
        }

        // Add the normal point for the station
        stationModel.append({"lng": coord.longitude, "lat": coord.latitude})
        Helper.add_station(coord)
    }

    function add_station(coord, name, map_group) {
        map_group.station_text.coordinate = coord
        map_group.station_text.text = name?name:""
        map_group.station.coordinate = coord

        Helper.add_station(coord)
    }

    function add_stop2(latitude, longitude) {
        stopModel.append({"lng": longitude, "lat": latitude})
    }

    function add_stop(latitude, longitude) {
        var stop_object = stop.createObject(appWindow)
        if(!stop_object) {
            console.debug("creating object failed")
            return
        }
        var coord = coord_component.createObject(appWindow)
        coord.latitude = latitude
        coord.longitude = longitude
        stop_object.coordinate = coord
        Helper.push_to_objects(stop_object)
    }

    // Adapted from: https://github.com/mapbox/polyline/blob/master/src/polyline.js
    function decodePolyline(str, precision) {
        var index = 0,
            lat = 0,
            lng = 0,
            coordinates = [],
            shift = 0,
            result = 0,
            jsbyte = null,
            latitude_change,
            longitude_change,
            factor = Math.pow(10, precision || 5);

        // Coordinates have variable length when encoded, so just keep
        // track of whether we've hit the end of the string. In each
        // loop iteration, a single coordinate is decoded.
        while (index < str.length) {

            // Reset shift, result, and jsbyte
            jsbyte = null;
            shift = 0;
            result = 0;

            do {
                jsbyte = str.charCodeAt(index++) - 63;
                result |= (jsbyte & 0x1f) << shift;
                shift += 5;
            } while (jsbyte >= 0x20);

            latitude_change = ((result & 1) ? ~(result >> 1) : (result >> 1));

            shift = result = 0;

            do {
                jsbyte = str.charCodeAt(index++) - 63;
                result |= (jsbyte & 0x1f) << shift;
                shift += 5;
            } while (jsbyte >= 0x20);

            longitude_change = ((result & 1) ? ~(result >> 1) : (result >> 1));

            lat += latitude_change;
            lng += longitude_change;

            coordinates.push([lat / factor, lng / factor]);
        }
        return coordinates;
    }
}
