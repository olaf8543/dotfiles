pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.containers
import qs.services

// One task list. The selected card is lit and outlined, the rest are dimmed,
// so the row reads as one card in focus rather than a grid.
//
// The tasks are held in a ListModel rather than bound straight to the card's
// rows. The board hands over a whole new array on every keystroke, and a view
// told only "here is a different array" can say nothing about which task
// arrived or left; matching on the task's id is what turns that into an insert
// or a remove, and an insert and a remove are what the animations hang off.
StyledRect {
    id: root

    // Shape: {title, loading, rows: [{id, title, notes, due, dueLabel, done, depth}]}
    required property var card
    required property bool selected
    // Which row the cursor is on, or -1 when this is not the selected card.
    required property int cursor
    required property int rowHeight

    // The list model is a child of this card, so nothing may sync into it
    // before the card is built.
    property bool built

    // Whether the first fill is behind us. A list of tasks that were already
    // there is not a list of tasks arriving, and the view starts a transition
    // a frame after the model changes, so the guard has to outlive the fill.
    property bool settled

    // How long a task that is leaving is held where it is. A completion earns
    // the pause -- it is what there is time to see the mark tick over in --
    // and every other way out of the list does not.
    readonly property int exitPause: Tasks.completing ? Tokens.anim.durations.normal : 0

    signal rowClicked(row: int)

    // Bring the list model in step with the card's rows, one row at a time.
    function sync(): void {
        const incoming = root.card?.rows ?? [];
        const ids = new Set(incoming.map(task => task.id));

        for (let i = rows.count - 1; i >= 0; i--)
            if (!ids.has(rows.get(i).taskId))
                rows.remove(i);

        for (let i = 0; i < incoming.length; i++) {
            const task = incoming[i];
            const at = root.rowOf(task.id);

            if (at === -1) {
                rows.insert(i, root.entryOf(task));
                continue;
            }

            if (at !== i)
                rows.move(at, i, 1);
            if (root.differs(rows.get(i), task))
                rows.set(i, root.entryOf(task));
        }
    }

    // What the model holds for one task. Its id is carried along to match on;
    // everything else is what a row draws.
    function entryOf(task: var): var {
        return {
            taskId: task.id,
            title: task.title,
            notes: task.notes,
            dueLabel: task.dueLabel,
            done: task.done,
            depth: task.depth
        };
    }

    function rowOf(taskId: string): int {
        for (let i = 0; i < rows.count; i++)
            if (rows.get(i).taskId === taskId)
                return i;
        return -1;
    }

    function differs(entry: var, task: var): bool {
        return entry.title !== task.title || entry.notes !== task.notes || entry.dueLabel !== task.dueLabel || entry.done !== task.done || entry.depth !== task.depth;
    }

    color: selected ? Colours.tPalette.m3surfaceContainerHighest : Colours.tPalette.m3surfaceContainer
    radius: Tokens.rounding.large
    opacity: selected ? 1 : 0.8

    onCardChanged: if (built)
        sync()

    Component.onCompleted: {
        built = true;
        sync();
    }

    Behavior on opacity {
        Anim {
            type: Anim.DefaultEffects
        }
    }

    ListModel {
        id: rows
    }

    Timer {
        interval: Tokens.anim.durations.normal
        running: true
        onTriggered: root.settled = true
    }

    StyledRect {
        anchors.fill: parent
        radius: parent.radius
        color: "transparent"
        border.width: root.selected ? 1 : 0
        border.color: Colours.palette.m3primary
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Tokens.padding.medium
        spacing: Tokens.spacing.small

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.extraSmall

            StyledText {
                Layout.fillWidth: true
                text: root.card?.title ?? ""
                font: Tokens.font.title.small
                color: root.selected ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                elide: Text.ElideRight
            }

            StyledText {
                text: rows.count
                font: Tokens.font.label.small
                color: Colours.palette.m3onSurfaceVariant
            }
        }

        // The tasks take whatever the title row leaves, so a short list keeps
        // its title level with every other card's.
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            StyledText {
                anchors.left: parent.left
                anchors.top: parent.top
                visible: rows.count === 0
                text: root.card?.loading ? qsTr("loading…") : qsTr("")
                font: Tokens.font.body.small
                color: Colours.palette.m3onSurfaceVariant
            }

            VerticalFadeListView {
                anchors.fill: parent

                model: rows
                currentIndex: root.cursor
                clip: true

                // Enough of the list stays around the cursor that walking with
                // j and k does not sit against an edge.
                highlightRangeMode: ListView.ApplyRange
                preferredHighlightBegin: root.rowHeight
                preferredHighlightEnd: Math.max(root.rowHeight, height - root.rowHeight * 2)

                // A task that arrives grows into its place in the list.
                add: Transition {
                    enabled: root.settled

                    ParallelAnimation {
                        Anim {
                            property: "opacity"
                            from: 0
                            to: 1
                            type: Anim.DefaultEffects
                        }

                        Anim {
                            property: "scale"
                            from: 0.9
                            to: 1
                            type: Anim.DefaultSpatial
                        }
                    }
                }

                // A task that leaves is held where it is for a beat -- long
                // enough for its mark to tick over -- and then goes.
                remove: Transition {
                    enabled: root.settled

                    PropertyAction {
                        property: "leaving"
                        value: true
                    }

                    PropertyAction {
                        property: "completing"
                        value: Tasks.completing
                    }

                    SequentialAnimation {
                        PauseAnimation {
                            duration: root.exitPause
                        }

                        ParallelAnimation {
                            Anim {
                                property: "opacity"
                                to: 0
                                type: Anim.FastEffects
                            }

                            Anim {
                                property: "scale"
                                to: 0.9
                                type: Anim.FastEffects
                            }
                        }
                    }
                }

                displaced: Transition {
                    Anim {
                        properties: "x,y"
                        type: Anim.DefaultSpatial
                    }
                }

                // The rows under a departing task wait the same beat before
                // they close the gap over it.
                removeDisplaced: Transition {
                    SequentialAnimation {
                        PauseAnimation {
                            duration: root.exitPause
                        }

                        Anim {
                            properties: "x,y"
                            type: Anim.DefaultSpatial
                        }
                    }
                }

                delegate: TaskRow {
                    required property int index

                    width: ListView.view.width
                    height: root.rowHeight

                    selected: !leaving && index === root.cursor

                    onClicked: root.rowClicked(index)
                }
            }
        }
    }
}
