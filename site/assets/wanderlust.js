// Same adventure list and daily pick as the addon (Wanderlust/Adventures.lua).
// Keep both lists in the same order.
(function (root) {
  var ADVENTURES = [
    { id: "wave", text: "Wave at 3 strangers" },
    { id: "cheer", text: "Cheer for 3 players" },
    { id: "thank", text: "Thank a stranger" },
    { id: "hug", text: "Hug someone" },
    { id: "bow", text: "Bow to a player of the other faction" },
    { id: "pet", text: "Pet a creature (/pet)" },
    { id: "dance", text: "Dance in an inn or a city" },
    { id: "zones", text: "Visit 3 different zones" },
    { id: "discover", text: "Set foot somewhere you've never been" },
    { id: "fish", text: "Catch 5 fish" },
    { id: "flight", text: "Take a flight path" },
    { id: "read", text: "Read a book, plaque or letter" },
    { id: "picture", text: "Take a screenshot of a view you like" },
    { id: "linger", text: "Linger 3 minutes in an inn or city" },
    { id: "group", text: "Join a group with someone" },
    { id: "hearth", text: "Use your hearthstone" }
  ];
  var M = 2147483647;
  function pick(dateString, count) {
    count = count || 3;
    var h = 5381, i;
    for (i = 0; i < dateString.length; i++) h = (h * 33 + dateString.charCodeAt(i)) % M;
    if (h === 0) h = 1;
    var picked = [], used = {};
    while (picked.length < count) {
      h = (h * 48271) % M;
      var idx = h % ADVENTURES.length;
      if (!used[idx]) { used[idx] = true; picked.push(ADVENTURES[idx]); }
    }
    return picked;
  }
  function dateKey(d) {
    var m = d.getMonth() + 1, day = d.getDate();
    return d.getFullYear() + "-" + (m < 10 ? "0" : "") + m + "-" + (day < 10 ? "0" : "") + day;
  }
  var api = { ADVENTURES: ADVENTURES, pick: pick, dateKey: dateKey };
  if (typeof module !== "undefined" && module.exports) module.exports = api;
  else root.Wanderlust = api;
})(this);
