pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

// Filling a task in: its title, when it is due, and its notes.
//
// The keys are the TUI's -- ctrl+s saves from any field, enter saves from the
// one-line fields, tab walks them, escape backs out, ctrl+u empties the field
// being typed in, and ctrl+d opens a month under the due date. There is no
// time of day because Google Tasks stores none; the API discards it.
//
// The title has the keyboard as soon as the form is up, so a task can be
// typed without reaching for the mouse.
Sheet {
    id: root

    // Shape: {type: "form", heading, draft: {title, notes, due}}
    required property var request

    // "YYYY-MM-DD" once gtasks has read what is typed in the due field, "" for
    // no date at all, and null while what is typed makes no sense as a date.
    property var resolvedDue: request.draft.due ?? ""

    property string dueError: ""
    property bool pickerOpen: false

    readonly property date pickedDay: resolvedDue ? isoToDate(resolvedDue) : new Date()

    // A date gtasks could not read keeps the form open with the reason under
    // the field, rather than throwing away what was typed.
    readonly property bool saveable: resolvedDue !== null

    function isoToDate(iso: string): date {
        const parts = iso.split("-").map(Number);
        return new Date(parts[0], parts[1] - 1, parts[2]);
    }

    function dateToIso(day: date): string {
        const padded = value => String(value).padStart(2, "0");
        return `${day.getFullYear()}-${padded(day.getMonth() + 1)}-${padded(day.getDate())}`;
    }

    // Walk the due date by whole days or whole months, writing where it lands
    // into the field. The first step off an empty field picks today rather
    // than stepping past it, so ctrl+d then right is "due today".
    function stepDue(days: int, months: int): void {
        if (!resolvedDue) {
            dueField.text = dateToIso(new Date());
            return;
        }
        const landed = isoToDate(resolvedDue);
        landed.setMonth(landed.getMonth() + months);
        landed.setDate(landed.getDate() + days);
        dueField.text = dateToIso(landed);
    }

    // The keys every field answers to, wherever the caret is.
    function handleFieldKey(field: var, event: var): void {
        if (!(event.modifiers & Qt.ControlModifier))
            return;
        if (event.key === Qt.Key_U)
            field.clear();
        else if (event.key === Qt.Key_S)
            save();
        else
            return;
        event.accepted = true;
    }

    function save(): void {
        if (!saveable)
            return;
        Tasks.answer({
            title: titleField.text,
            due: resolvedDue,
            notes: notesField.text
        });
    }

    heading: request.heading
    focusField: titleField
    contentWidth: 480

    Keys.onEscapePressed: Tasks.answer(null)

    Connections {
        function onDueResolved(input: string, date: var, error: var): void {
            // An answer for something typed since is stale; the answer for
            // what is in the field now is already on its way.
            if (input !== dueField.text)
                return;
            root.resolvedDue = error ? null : (date ?? "");
            root.dueError = error ?? "";
        }

        target: Tasks
    }

    Field {
        id: titleField

        label: qsTr("Title")
        text: root.request.draft.title
        nextField: dueField
        previousField: notesField
    }

    Field {
        id: dueField

        label: qsTr("Due")
        text: root.request.draft.due ?? ""
        nextField: notesField
        previousField: titleField

        // What gtasks made of what is typed, as it is typed, and the shapes
        // it will read while there is nothing to make anything of.
        hint: {
            if (root.dueError)
                return root.dueError;
            if (root.resolvedDue)
                return qsTr("due %1").arg(root.resolvedDue);
            return qsTr("no due date \u00b7 today, +3d, monday, 2026-09-17");
        }
        hintColour: root.dueError ? Colours.palette.m3error : Colours.palette.m3onSurfaceVariant

        onTextChanged: Tasks.resolveDue(text)

        // An open month owns the arrow keys, which is why tab is what moves
        // between the fields while it is up.
        Keys.onPressed: event => {
            root.handleFieldKey(dueField, event);
            if (event.accepted)
                return;
            if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_D)
                root.pickerOpen = !root.pickerOpen;
            else if (!root.pickerOpen)
                return;
            else if (event.key === Qt.Key_Left)
                root.stepDue(-1, 0);
            else if (event.key === Qt.Key_Right)
                root.stepDue(1, 0);
            else if (event.key === Qt.Key_Up)
                root.stepDue(-7, 0);
            else if (event.key === Qt.Key_Down)
                root.stepDue(7, 0);
            else if (event.key === Qt.Key_PageUp)
                root.stepDue(0, -1);
            else if (event.key === Qt.Key_PageDown)
                root.stepDue(0, 1);
            else
                return;
            event.accepted = true;
        }
    }

    MonthGrid {
        Layout.alignment: Qt.AlignHCenter
        visible: root.pickerOpen

        shown: root.pickedDay
        picked: root.resolvedDue ?? ""

        onDayPicked: iso => dueField.text = iso
    }

    NotesField {
        id: notesField

        Layout.fillWidth: true

        label: qsTr("Notes")
        text: root.request.draft.notes
        surfaceColour: root.color
        nextField: titleField
        previousField: dueField

        Keys.onPressed: event => root.handleFieldKey(notesField, event)
    }

    // One line of the form. The field's own floating label names it, so only
    // a field with something to say carries a line under it. Every one of them
    // saves on enter and answers to the same control keys.
    component Field: ColumnLayout {
        id: field

        required property string label

        property alias text: input.text
        property string hint
        property string placeholderText: label
        property color hintColour: Colours.palette.m3onSurfaceVariant

        // Where tab and shift+tab go from here.
        property Item nextField
        property Item previousField

        function clear(): void {
            input.clear();
        }

        function takeFocus(): void {
            input.forceActiveFocus();
            // At the end of what is already there: arriving at a field is not
            // a reason to lose the title of the task being edited to the next
            // keystroke.
            input.cursorPosition = input.length;
        }

        Layout.fillWidth: true
        spacing: Tokens.spacing.extraSmall

        // Focus handed to the line rather than to its field lands on the box
        // around the text, which is nothing to type into.
        onActiveFocusChanged: if (activeFocus)
            takeFocus()

        StyledTextField {
            id: input

            Layout.fillWidth: true

            placeholderText: field.placeholderText
            verticalPadding: Tokens.padding.medium

            KeyNavigation.tab: field.nextField
            KeyNavigation.backtab: field.previousField

            onAccepted: root.save()

            Keys.onPressed: event => root.handleFieldKey(field, event)
        }

        StyledText {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.padding.medium
            visible: field.hint.length > 0
            text: field.hint
            font: Tokens.font.label.small
            color: field.hintColour
            elide: Text.ElideRight
        }
    }
}
