.pragma library
.import "vehicleheading.js" as VehicleHeading

var expirySeconds = 60;

// MQTT feed IDs are case-sensitive. They are independent of the routing endpoint.
var regionalFeeds = [
    "tampere", "LINKKI", "Lappeenranta", "Joensuu", "Kuopio", "FOLI", "OULU",
    "Hameenlinna", "Lahti", "Vaasa", "Mikkeli", "Pori", "Kouvola", "Kotka",
    "Rovaniemi", "Salo", "Kajaani", "VARELY", "Rauma", "digitraffic", "Harma",
    "Korsisaari", "IngvesSvanback"
];
var feedNames = Object.create(null);
regionalFeeds.forEach(function(feed) {
    feedNames[feed.toLowerCase()] = feed;
});

function sourceRoutes(legs, region) {
    var seen = Object.create(null);
    var sources = {
        hfp: [], regional: [], routes: Object.create(null), fallback: [], unsupported: 0
    };
    for (var index = 0; index < legs.length; ++index) {
        var leg = legs[index];
        var gtfsId = leg.gtfsId || "";
        var routeKey = gtfsId || VehicleHeading.key([leg.type, leg.code]);
        if (!routeKey) {
            ++sources.unsupported;
            continue;
        }
        if (seen[routeKey])
            continue;
        seen[routeKey] = true;

        var separator = gtfsId.indexOf(":");
        var feed = separator > 0 ? gtfsId.slice(0, separator).toLowerCase() : "";
        var route = separator > 0 ? gtfsId.slice(separator + 1) : "";
        var routeInfo = {key: routeKey, code: leg.code, type: leg.type};

        var fallback = leg.code && ((region === "tampere" && (!feed || feed === "tampere"))
                                    || (region === "turku" && (!feed || feed === "foli")));
        if (fallback)
            sources.fallback.push(routeInfo);

        var filter = "";
        if (route && !/[\/+\#\u0000]/.test(route)) {
            if (feed === "hsl") {
                filter = "/hfp/v2/journey/ongoing/vp/+/+/+/" + route + "/#";
                routeInfo.streamKey = streamRouteKey("HSL", route);
                sources.hfp.push(filter);
            } else if (feedNames[feed]) {
                var brokerFeed = feedNames[feed];
                filter = "/gtfsrt/vp/" + brokerFeed + "/+/+/+/" + route + "/#";
                routeInfo.streamKey = streamRouteKey(brokerFeed, route);
                sources.regional.push(filter);
            }
            if (filter)
                sources.routes[routeInfo.streamKey] = routeInfo;
        }
        if (!filter && !fallback)
            ++sources.unsupported;
    }
    return sources;
}

function streamRouteKey(feed, route) {
    return feed + ":" + route;
}

function legacyRoute(routes, mode, code) {
    for (var index = 0; index < routes.length; ++index) {
        var candidate = routes[index];
        if (candidate.type !== mode)
            continue;
        if (candidate.code === code
                || (mode === "bus" && candidate.code.replace(/[A-Z]$/, "") === code.replace(/[A-Z]$/, "")))
            return candidate;
    }
    return null;
}

function isFresh(time, now) {
    return time > 0 && now - time < expirySeconds && time - now < expirySeconds;
}

function positionRow(position, route, now, headingHistory, previousTime, colors) {
    var latitude = VehicleHeading.number(position.latitude);
    var longitude = VehicleHeading.number(position.longitude);
    var time = position.time === undefined ? now : VehicleHeading.number(position.time);
    if (!isFresh(time, now) || (previousTime !== undefined && time <= previousTime)
            || !(Math.abs(latitude) <= 90 && Math.abs(longitude) <= 180))
        return null;

    var id = VehicleHeading.key([position.source, position.feed, position.id]);
    if (!id)
        return null;
    var heading = VehicleHeading.update(headingHistory, {
        id: id, time: time, latitude: latitude, longitude: longitude,
        trip: JSON.stringify(position.journey), bearing: position.bearing, stopped: position.stopped
    }, now, expirySeconds);
    if (heading.ignored)
        return null;

    var speed = VehicleHeading.number(position.speed);
    var hasSpeed = isFinite(speed) && speed >= 0;
    var mode = position.mode.toLowerCase();
    if (mode === "train")
        mode = "rail";
    else if (mode === "metro")
        mode = "subway";
    else if (mode === "ubus" || mode === "robot")
        mode = "bus";
    return {
        modelUniqueId: id, modelSource: position.source, modelRoute: route.key,
        modelTime: time, modelExpiresAt: Math.min(time, now) + expirySeconds,
        modelLatitude: latitude, modelLongitude: longitude,
        modelCode: position.code || route.code,
        modelColor: colors[mode] || colors[route.type] || colors.unknown,
        modelSpeed: hasSpeed ? Math.round(speed * 3.6) : 0, modelHasSpeed: hasSpeed,
        modelBearing: heading.modelBearing, modelHasBearing: heading.modelHasBearing
    };
}
