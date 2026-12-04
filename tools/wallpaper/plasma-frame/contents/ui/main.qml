import QtQuick
import org.kde.plasma.plasmoid

WallpaperItem {
    id: root
    property string framePath: configuration.framePath
    property int visibleFrame: 0
    property bool missingFrame: false

    Rectangle {
        anchors.fill: parent
        color: "#333240"
    }

    Repeater {
        id: frames
        model: 2

        Image {
            required property int index
            anchors.fill: parent
            fillMode: Image.PreserveAspectCrop
            smooth: false
            cache: false
            asynchronous: true
            visible: index === root.visibleFrame && status === Image.Ready

            onStatusChanged: {
                if (status === Image.Ready) {
                    root.visibleFrame = index;
                    root.missingFrame = false;
                } else if (status === Image.Error) {
                    root.missingFrame = true;
                }
            }
        }
    }

    Timer {
        interval: root.missingFrame ? 500 : 33
        repeat: true
        running: root.framePath.startsWith("/")
        onTriggered: {
            const next = frames.itemAt(1 - root.visibleFrame);
            if (!next || next.status === Image.Loading)
                return;
            next.source = "";
            next.source = "file://" + encodeURI(root.framePath);
        }
    }
}
