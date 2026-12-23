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

.pragma library

var endpoints = {
    tampere: "http://data.itsfactory.fi/siriaccess/vm/json",
    turku: "http://data.foli.fi/siri/vm"
};

function requestPositions(region, callback) {
    var request = new XMLHttpRequest();
    request.open("GET", endpoints[region]);
    request.setRequestHeader("Cache-Control", "no-cache");
    request.onreadystatechange = function() {
        if (request.readyState !== XMLHttpRequest.DONE)
            return;

        var positions = [];
        if (request.status === 200) {
            try {
                positions = parsePositions(JSON.parse(request.responseText), region);
            } catch (error) {
                // Leave the last valid positions visible until they expire.
            }
        }
        callback(positions);
    };
    request.send();
    return request;
}

function timestamp(value) {
    if (value === undefined || value === null || value === "")
        return undefined;
    var seconds = Number(value);
    if (isNaN(seconds))
        return Date.parse(value) / 1000;
    return seconds > 1e11 ? seconds / 1000 : seconds;
}

function parsePositions(data, region) {
    var positions = [];
    if (region === "tampere") {
        var activities = data.Siri.ServiceDelivery.VehicleMonitoringDelivery[0].VehicleActivity || [];
        for (var index = 0; index < activities.length; ++index) {
            var activity = activities[index];
            var journey = activity.MonitoredVehicleJourney || {};
            var code = (journey.LineRef || {}).value;
            if (code === undefined)
                continue;
            code = String(code);
            var location = journey.VehicleLocation || {};
            var frame = journey.FramedVehicleJourneyRef || {};
            positions.push({
                source: "siri", feed: region, id: (journey.VehicleRef || {}).value,
                code: code, mode: code === "1" || code === "3" ? "tram" : "bus",
                time: timestamp(activity.RecordedAtTime), latitude: location.Latitude, longitude: location.Longitude,
                journey: [code, (journey.DirectionRef || {}).value,
                          (frame.DataFrameRef || {}).value, frame.DatedVehicleJourneyRef],
                bearing: journey.Bearing, stopped: (journey.MonitoredCall || {}).VehicleAtStop === true
            });
        }
    } else {
        for (var key in data.result.vehicles) {
            var vehicle = data.result.vehicles[key];
            if (!vehicle.monitored || vehicle.lineref === undefined)
                continue;
            var line = String(vehicle.lineref);
            positions.push({
                source: "siri", feed: region, id: vehicle.vehicleref || key, code: line, mode: "bus",
                time: timestamp(vehicle.recordedattime), latitude: vehicle.latitude, longitude: vehicle.longitude,
                journey: [line, vehicle.directionref, vehicle.originaimeddeparturetime],
                bearing: vehicle.bearing, stopped: vehicle.vehicleatstop === true
            });
        }
    }
    return positions;
}
