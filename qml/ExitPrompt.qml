import QtQuick

// back at the top of the app: leave noonix tv? (stay has the focus, so a stray back is harmless)
Confirm {
    signal stay()
    signal leave()
    function ask() { open({ symbol: "power", title: qsTr("Exit Noonix TV?"), ok: qsTr("Exit"), cancel: qsTr("Stay"), yes: function () { leave() }, no: function () { stay() } }) }
}
