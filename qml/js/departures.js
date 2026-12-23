.pragma library

var stopLimit = 5;
var departureLimit = 20;
var candidateCount = 60;
var windowSeconds = 10800;

function stopDetails(stop) {
    if (stop.code && stop.platformCode && stop.code !== stop.platformCode)
        return stop.code + " · " + stop.platformCode;
    return stop.code || stop.platformCode || "";
}

function stopLabel(stop) {
    var details = stopDetails(stop) || stop.gtfsId;
    return details ? stop.name + " (" + details + ")" : stop.name;
}

function stopIndex(stops, id) {
    for (var index = 0; index < stops.length; ++index) {
        if (stops[index].gtfsId === id)
            return index;
    }
    return -1;
}

function searchResults(stops, region) {
    var results = [];
    var ids = Object.create(null);
    var hasCenter = region.boundarycirclelat && region.boundarycirclelon;
    for (var index = 0; index < stops.length; ++index) {
        var stop = stops[index];
        if (!stop || !stop.gtfsId || ids[stop.gtfsId])
            continue;
        var distance = 0;
        if (hasCenter) {
            if (!validNumber(stop.lat) || !validNumber(stop.lon))
                continue;
            distance = kilometersFrom(stop, region.boundarycirclelat, region.boundarycirclelon);
            if (distance > 40)
                continue;
        }
        ids[stop.gtfsId] = true;
        results.push({
            gtfsId: stop.gtfsId, name: stop.name, code: stop.code || "",
            platformCode: stop.platformCode || "", distance: distance
        });
    }
    results.sort(function(a, b) {
        return a.distance - b.distance || a.name.localeCompare(b.name) || a.gtfsId.localeCompare(b.gtfsId);
    });
    return results;
}

function kilometersFrom(stop, latitude, longitude) {
    var radians = Math.PI / 180;
    var lat = Math.sin((stop.lat - latitude) * radians / 2);
    var lon = Math.sin((stop.lon - longitude) * radians / 2);
    var a = lat * lat + lon * lon * Math.cos(latitude * radians) * Math.cos(stop.lat * radians);
    return 12742 * Math.asin(Math.min(1, Math.sqrt(a)));
}

function departureQuery(stops, indices, start, count) {
    var definitions = ["$start: Long!", "$count: Int!"];
    var fields = [];
    var variables = {start: start, count: count};
    for (var index = 0; index < indices.length; ++index) {
        var alias = "stop" + indices[index];
        definitions.push("$" + alias + ": String!");
        variables[alias] = stops[indices[index]].gtfsId;
        fields.push(alias + ": stop(id: $" + alias + ") { name code platformCode"
                    + " stoptimesWithoutPatterns(startTime: $start, timeRange: " + windowSeconds
                    + ", numberOfDepartures: $count, omitCanceled: true, omitNonPickups: true) {"
                    + " serviceDay scheduledDeparture realtimeDeparture realtime realtimeState pickupType"
                    + " headsign trip { tripHeadsign route { shortName longName } } } }");
    }
    return {
        query: "query StopDepartures(" + definitions.join(", ") + ") { " + fields.join(" ") + " }",
        variables: variables
    };
}

function validNumber(value) {
    return typeof value === "number" && isFinite(value);
}

function compareDepartures(a, b) {
    return a.timestamp - b.timestamp || a.stopIndex - b.stopIndex || a.sequence - b.sequence;
}

function stopDepartures(response, stop, index, start) {
    var rows = [];
    var label = stopLabel({
        name: response.name || stop.name, code: response.code || stop.code,
        platformCode: response.platformCode || stop.platformCode, gtfsId: stop.gtfsId
    });
    var times = response.stoptimesWithoutPatterns;
    for (var sequence = 0; sequence < times.length; ++sequence) {
        var time = times[sequence];
        if (!time || time.realtimeState === "CANCELED" || time.pickupType === "NONE"
                || !validNumber(time.serviceDay))
            continue;
        var live = time.realtime === true && validNumber(time.realtimeDeparture);
        var offset = live ? time.realtimeDeparture : time.scheduledDeparture;
        var timestamp = time.serviceDay + offset;
        if (!validNumber(offset) || timestamp < start || timestamp >= start + windowSeconds)
            continue;
        var trip = time.trip || {};
        var route = trip.route || {};
        rows.push({
            timestamp: timestamp, live: live, line: route.shortName || route.longName || "",
            destination: time.headsign || trip.tripHeadsign || "", boardingStop: label,
            stopIndex: index, sequence: sequence
        });
    }
    rows.sort(compareDepartures);
    return rows.slice(0, departureLimit);
}

function mergeDepartures(results) {
    var rows = [];
    for (var index = 0; index < results.length; ++index) {
        if (results[index])
            rows = rows.concat(results[index]);
    }
    rows.sort(compareDepartures);
    return rows.slice(0, departureLimit);
}
