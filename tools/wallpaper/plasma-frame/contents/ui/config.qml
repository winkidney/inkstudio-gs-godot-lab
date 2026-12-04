import QtQuick
import QtQuick.Controls

TextField {
    property alias cfg_framePath: field.text
    id: field
    placeholderText: qsTr("Absolute path to frame.jpg")
}
