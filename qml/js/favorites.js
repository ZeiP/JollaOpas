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

// Adapted from:http://www.developer.nokia.com/Community/Wiki/How-to_create_a_persistent_settings_database_in_Qt_Quick_%28QML%29

.import QtQuick.LocalStorage 2.0 as Sql

// First, let's create a short helper function to get the database connection
function getDatabase() {
     return Sql.LocalStorage.openDatabaseSync("JollaOpas", "1.0", "StorageDatabase", 100000);
}

// At the start of the application, we can initialize the tables we need if they haven't been created yet
function initialize() {
    var db = getDatabase();

    db.transaction(
        function(tx) {
            // Create the settings table if it doesn't already exist
            // If the table exists, this is skipped
            // Type is just preparation for possibly different favorite types in the future
            tx.executeSql('CREATE TABLE IF NOT EXISTS favorites(coord TEXT UNIQUE, type TEXT NOT NULL, api TEXT NOT NULL, name TEXT NOT NULL);');
            // Favourite routes, fixed amount of 4 per City, in different table
            tx.executeSql('CREATE TABLE IF NOT EXISTS favoriteRoutes(routeIndex INTEGER PRIMARY KEY AUTOINCREMENT, type TEXT NOT NULL, api TEXT NOT NULL, fromCoord TEXT NOT NULL, fromName TEXT NOT NULL, toCoord TEXT NOT NULL, toName TEXT NOT NULL);');
            tx.executeSql('CREATE TABLE IF NOT EXISTS favoriteStops (region TEXT NOT NULL, stopId TEXT NOT NULL, name TEXT NOT NULL, code TEXT NOT NULL, platformCode TEXT NOT NULL, PRIMARY KEY (region, stopId));');
            tx.executeSql('CREATE TABLE IF NOT EXISTS departureBoards (boardId INTEGER PRIMARY KEY AUTOINCREMENT, region TEXT NOT NULL, name TEXT NOT NULL, nameKey TEXT NOT NULL, stops TEXT NOT NULL, UNIQUE (region, nameKey));');
          });
}

function favoriteStops(region) {
    var stops = [];
    getDatabase().readTransaction(function(tx) {
        var result = tx.executeSql('SELECT stopId, name, code, platformCode FROM favoriteStops WHERE region = ? ORDER BY name COLLATE NOCASE, code, stopId;', [region]);
        for (var index = 0; index < result.rows.length; ++index) {
            var row = result.rows.item(index);
            stops.push({gtfsId: row.stopId, name: row.name, code: row.code, platformCode: row.platformCode});
        }
    });
    return stops;
}

function setStopFavorite(region, stop, favorite) {
    getDatabase().transaction(function(tx) {
        if (favorite) {
            tx.executeSql("INSERT OR REPLACE INTO favoriteStops (region, stopId, name, code, platformCode) VALUES (?, ?, ?, COALESCE(?, ''), COALESCE(?, ''));",
                          [region, stop.gtfsId, stop.name, stop.code || "", stop.platformCode || ""]);
        } else {
            tx.executeSql('DELETE FROM favoriteStops WHERE region = ? AND stopId = ?;', [region, stop.gtfsId]);
        }
    });
}

function departureBoards(region) {
    var boards = [];
    getDatabase().readTransaction(function(tx) {
        var result = tx.executeSql('SELECT boardId, name, stops FROM departureBoards WHERE region = ? ORDER BY name COLLATE NOCASE, boardId;', [region]);
        for (var index = 0; index < result.rows.length; ++index) {
            var row = result.rows.item(index);
            var stops = JSON.parse(row.stops);
            boards.push({id: row.boardId, name: row.name, stops: stops});
        }
    });
    return boards;
}

function saveDepartureBoard(region, boardId, name, stops) {
    var savedId = 0;
    getDatabase().transaction(function(tx) {
        var nameKey = name.toLowerCase();
        var encoded = JSON.stringify(stops);
        if (boardId) {
            var updated = tx.executeSql('UPDATE departureBoards SET name = ?, nameKey = ?, stops = ? WHERE region = ? AND boardId = ?;',
                                        [name, nameKey, encoded, region, boardId]);
            if (updated.rowsAffected)
                savedId = boardId;
        } else {
            var inserted = tx.executeSql('INSERT INTO departureBoards (region, name, nameKey, stops) VALUES (?, ?, ?, ?);',
                                         [region, name, nameKey, encoded]);
            savedId = Number(inserted.insertId);
        }
    });
    return savedId;
}

function deleteDepartureBoard(region, boardId) {
    getDatabase().transaction(function(tx) {
        tx.executeSql('DELETE FROM departureBoards WHERE region = ? AND boardId = ?;', [region, boardId]);
    });
}

// This function is used to write a setting into the database
function addFavorite(name, coord) {
    var db = getDatabase();
    var res = "";
    db.transaction(function(tx) {
                       var rs = tx.executeSql('SELECT coord,name FROM favorites WHERE coord = ?', coord);
                       if (rs.rows.length > 0) {
                           res = "Not exist"
                       }
                       else {
                           rs = tx.executeSql('INSERT INTO favorites (coord,type,api,name) VALUES (?,?,?,?);', [coord,'normal',appWindow.currentApi,name]);
                           if (rs.rowsAffected > 0) {
                               res = "OK";
                           } else {
                               res = "Error";
                           }
                       }
                   });
  // The function returns “OK” if it was successful, or “Error” if it wasn't
  return res;
}

// This function is used to write a setting into the database
function addFavoriteRoute(type, api, fromCoord, fromName, toCoord, toName, updatemodel) {
    var db = getDatabase();
    var res = "";
    var rs = {};
    db.transaction(function(tx) {
        if (type == 'cover') {
            // Replace the possibly existing cover favorite for this api
            rs = tx.executeSql('DELETE FROM favoriteRoutes WHERE type = ? AND api = ?;', [type,api]);
            rs = tx.executeSql('INSERT INTO favoriteRoutes (type,api, fromCoord,fromName,toCoord,toName) VALUES (?,?,?,?,?,?);', [type,api,fromCoord,fromName,toCoord,toName]);
            if (rs.rowsAffected === 1) {
                res = "OK";
            }
            else {
                res = "Error";
            }
        }
        else {
            rs = tx.executeSql('SELECT routeIndex FROM favoriteRoutes WHERE type = ? AND api = ?', [type,api]);
            // Check that there is still place for favoriteRoute (limited up to 4 per City)
            if (rs.rows.length >= 10) {
                res = "Error"
            }
            else {
                rs = tx.executeSql('INSERT INTO favoriteRoutes (type,api,fromCoord,fromName,toCoord,toName) VALUES (?,?,?,?,?,?);', [type,api,fromCoord,fromName,toCoord,toName]);
                if (rs.rowsAffected === 1) {
                    updatemodel.clear()
                    getFavoriteRoutes('normal',api,updatemodel)
                    res = "OK";
                } else {
                    res = "Error";
                }
            }
        }
    }
    );
    // The function returns “OK” if it was successful, or “Error” if it wasn't
    return res;
}

// This function is used to write a setting into the database
function updateFavorite(name, coord, updatemodel) {
    var db = getDatabase();
    var res = "";
    db.transaction(function(tx) {
                       var rs = tx.executeSql('SELECT coord,name FROM favorites WHERE coord = ?', coord);
                       if (rs.rows.length != 1) {
                           res = "Not exist"
                       }
                       else {
                           rs = tx.executeSql('UPDATE favorites SET name = ? WHERE coord = ?', [name,coord]);
                           if (rs.rowsAffected > 0) {
                               res = "OK";
                               updatemodel.clear()
                               getFavorites(updatemodel)
                           } else {
                               res = "Error";
                           }
                       }
                   });
  // The function returns “OK” if it was successful, or “Error” if it wasn't
  return res;
}

// This function is used to write a setting into the database
function deleteFavorite(coord, updatemodel) {
   // setting: string representing the setting name (eg: “username”)
   // value: string representing the value of the setting (eg: “myUsername”)
   var db = getDatabase();
   var res = "";
   db.transaction(function(tx) {
        var rs = tx.executeSql('DELETE FROM favorites WHERE coord = ?;', coord);
              if (rs.rowsAffected > 0) {
                res = "OK";
                  updatemodel.clear()
                  getFavorites(updatemodel)
              } else {
                res = "Error";
              }
        }
  );
  // The function returns “OK” if it was successful, or “Error” if it wasn't
  return res;
}

// This function is used to write a setting into the database
function deleteFavoriteRoute(routeIndex, api, updatemodel) {
   // setting: string representing the setting name (eg: “username”)
   // value: string representing the value of the setting (eg: “myUsername”)
   var db = getDatabase();
   var res = "";
   db.transaction(function(tx) {
        var rs = tx.executeSql('DELETE FROM favoriteRoutes WHERE routeIndex = ? AND api = ?;', [routeIndex,api]);
              if (rs.rowsAffected == 1) {
                res = "OK";
                  updatemodel.clear()
                  getFavoriteRoutes('normal',api,updatemodel)
              } else {
                res = "Error";
              }
        }
  );
  // The function returns “OK” if it was successful, or “Error” if it wasn't
  return res;
}

// This function is used to retrieve a setting from the database
function getFavorites(model) {
   var db = getDatabase();
   var res="";
   db.transaction(function(tx) {
     var rs = tx.executeSql('SELECT coord,name FROM favorites WHERE api = ?', appWindow.currentApi);
     if (rs.rows.length > 0) {
         for(var i = 0; i < rs.rows.length; i++) {
             var output = {}
             output.modelData = rs.rows.item(i).name;
             output.coord = rs.rows.item(i).coord;
             output.type = "favorite"
             model.append(output)
         }
     } else {
         res = "Unknown";
     }
  })
  // The function returns “Unknown” if the setting was not found in the database
  // For more advanced projects, this should probably be handled through error codes
  return res
}

// This function is used to retrieve a setting from the database
function getFavoriteRoutes(type, api, model) {
    var db = getDatabase();
    var res = "";
    var rs = {};
    db.transaction(function(tx) {
        if (type == 'cover') {
            rs = tx.executeSql('SELECT fromCoord,fromName,toCoord,toName FROM favoriteRoutes WHERE type = ? AND api = ?', [type,api]);
            if (rs.rows.length == 1) {
                model.modelFromCoord = rs.rows.item(0).fromCoord;
                model.modelFromName = rs.rows.item(0).fromName;
                model.modelToCoord = rs.rows.item(0).toCoord;
                model.modelToName = rs.rows.item(0).toName;
                model.modelType = "favoriteRoute"
            }
            else {
                res = "Unknown";
            }
        }
        else {
            rs = tx.executeSql('SELECT routeIndex,fromCoord,fromName,toCoord,toName FROM favoriteRoutes WHERE type = ? AND api = ?', [type,api]);
            if (rs.rows.length > 0) {
                for(var i = 0; i < rs.rows.length; i++) {
                    var output = {}
                    output.modelRouteIndex = rs.rows.item(i).routeIndex;
                    output.modelFromCoord = rs.rows.item(i).fromCoord;
                    output.modelFromName = rs.rows.item(i).fromName;
                    output.modelToCoord = rs.rows.item(i).toCoord;
                    output.modelToName = rs.rows.item(i).toName;
                    output.modelType = "favoriteRoute"
                    model.append(output)
                }
            } else {
                res = "Unknown";
            }
        }
    })
  // The function returns “Unknown” if the setting was not found in the database
  // For more advanced projects, this should probably be handled through error codes
  return res
}
