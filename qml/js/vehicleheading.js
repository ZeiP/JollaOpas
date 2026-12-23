.pragma library

var expirySeconds = 30
var minimumMovement = 15
var degreesToRadians = Math.PI / 180

function number(value) {
    if (typeof value !== "number" && (typeof value !== "string" || value.trim() === ""))
        return NaN

    return Number(value)
}

function key(parts) {
    var values = []
    for (var i = 0; i < parts.length; ++i) {
        var part = parts[i]
        if (typeof part === "string" && part.trim() !== "")
            values.push(part.trim())
        else if (typeof part === "number" && isFinite(part))
            values.push(String(part))
        else
            return undefined
    }
    return JSON.stringify(values)
}

function prune(history, now) {
    for (var id in history) {
        if (now - history[id].time >= expirySeconds)
            delete history[id]
    }
}

function movementBearing(previous, latitude, longitude) {
    var fromLat = previous.latitude * degreesToRadians
    var toLat = latitude * degreesToRadians
    var deltaLon = (longitude - previous.longitude) * degreesToRadians
    var sinHalfLat = Math.sin((toLat - fromLat) / 2)
    var sinHalfLon = Math.sin(deltaLon / 2)
    var haversine = sinHalfLat * sinHalfLat + Math.cos(fromLat) * Math.cos(toLat) * sinHalfLon * sinHalfLon
    var distance = 12742000 * Math.asin(Math.sqrt(Math.min(1, haversine)))
    if (distance < minimumMovement)
        return undefined

    var east = Math.sin(deltaLon) * Math.cos(toLat)
    var north = Math.cos(fromLat) * Math.sin(toLat) - Math.sin(fromLat) * Math.cos(toLat) * Math.cos(deltaLon)
    return (Math.atan2(east, north) / degreesToRadians + 360) % 360
}

function result(bearing, ignored) {
    return {
        modelBearing: bearing === undefined ? 0 : bearing,
        modelHasBearing: bearing !== undefined,
        ignored: ignored
    }
}

function update(history, observation, now, observationExpiry) {
    var time = number(observation.time)
    var latitude = number(observation.latitude)
    var longitude = number(observation.longitude)
    var bearing = number(observation.bearing)
    bearing = bearing >= 0 && bearing <= 360 ? bearing % 360 : undefined

    var previous = observation.id && history[observation.id]
    if (previous && now - previous.time >= expirySeconds)
        previous = undefined

    var trip = observation.trip
    var tripChanged = previous && previous.trip !== undefined && trip !== undefined && previous.trip !== trip
    if (previous && time > 0 && time <= previous.time)
        return result(tripChanged ? undefined : previous.bearing, true)

    if (!observation.id || !isFinite(time) || time <= 0 ||
            time - now >= expirySeconds || !(Math.abs(latitude) <= 90 && Math.abs(longitude) <= 180))
        return result(bearing, false)

    if (now - time >= (observationExpiry || expirySeconds))
        return result(undefined, true)

    if (previous && !tripChanged && time - previous.time < expirySeconds) {
        previous.time = time
        if (trip !== undefined)
            previous.trip = trip

        if (bearing === undefined && !observation.stopped)
            bearing = movementBearing(previous, latitude, longitude)
        if (bearing !== undefined) {
            previous.latitude = latitude
            previous.longitude = longitude
            previous.bearing = bearing
        }
        return result(previous.bearing, false)
    }

    history[observation.id] = {trip: trip, time: time, latitude: latitude, longitude: longitude, bearing: bearing}
    return result(bearing, false)
}
