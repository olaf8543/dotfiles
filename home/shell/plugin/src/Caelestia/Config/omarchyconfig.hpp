#pragma once

#include "settings/objectnode.hpp"
#include "common.hpp"

namespace caelestia::config {

// The knobs belonging to the panels and services this fork adds on top of
// caelestia. Upstream has no section for them, and they are settings rather
// than state, so they live in shell.json beside every other caelestia setting
// instead of in a sidecar file of their own.
//
// The calendar panel is the exception: its preferences (hidden calendars, week
// start) already persist in ~/.config/omarchy/calendar-panel.json, which the
// panel's own settings view writes. Two writers of one preference disagree, so
// nothing here duplicates that file.

class OmarchyTasks : public settings::ObjectNode {
    CONFIG_NODE(OmarchyTasks, settings::ObjectNode)

    CONFIG_PROPERTY(int, cardWidth, 320)
    CONFIG_PROPERTY(int, maxCards, 3)
    CONFIG_PROPERTY(qreal, maxHeight, 0.62)
};

class OmarchyMessages : public settings::ObjectNode {
    CONFIG_NODE(OmarchyMessages, settings::ObjectNode)

    CONFIG_PROPERTY(int, panelWidth, 560)
    CONFIG_PROPERTY(int, conversationCount, 50)
    CONFIG_PROPERTY(int, messageCount, 100)
};

class OmarchyAgents : public settings::ObjectNode {
    CONFIG_NODE(OmarchyAgents, settings::ObjectNode)

    CONFIG_PROPERTY(int, refreshInterval, 60000)
};

class OmarchyUpdates : public settings::ObjectNode {
    CONFIG_NODE(OmarchyUpdates, settings::ObjectNode)

    CONFIG_PROPERTY(bool, autoCheck, true)
    CONFIG_PROPERTY(int, checkInterval, 21600000)
};

class OmarchyConfig : public settings::ObjectNode {
    CONFIG_NODE(OmarchyConfig, settings::ObjectNode)

    CONFIG_SUBOBJECT(OmarchyTasks, tasks)
    CONFIG_SUBOBJECT(OmarchyMessages, messages)
    CONFIG_SUBOBJECT(OmarchyAgents, agents)
    CONFIG_SUBOBJECT(OmarchyUpdates, updates)
};

} // namespace caelestia::config
