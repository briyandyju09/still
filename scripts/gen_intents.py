"""Generates Apps/StillWidgets/StillIntents.intentdefinition (Xcode intent definition plist).

Two widget configuration intents, each with one enum parameter `slot` (1-8):
  DidI      -> generated class DidIIntent
  Countdown -> generated class CountdownIntent
"""
import plistlib
import sys

NS = "StlNS1"

slot_names = ["one", "two", "three", "four", "five", "six", "seven", "eight"]


def enum(name, label_prefix):
    values = [{
        "INEnumValueDisplayName": "unknown",
        "INEnumValueDisplayNameID": f"{name}-unknown",
        "INEnumValueName": "unknown",
    }]
    for i, n in enumerate(slot_names, start=1):
        values.append({
            "INEnumValueDisplayName": f"{label_prefix} {i}",
            "INEnumValueDisplayNameID": f"{name}-{n}",
            "INEnumValueIndex": i,
            "INEnumValueName": n,
        })
    return {
        "INEnumDisplayName": name,
        "INEnumDisplayNameID": f"{name}-display",
        "INEnumGeneratesHeader": True,
        "INEnumName": name,
        "INEnumType": "Regular",
        "INEnumValues": values,
    }


def intent(name, title, desc, enum_name, param_label):
    return {
        "INIntentCategory": "information",
        "INIntentDescription": desc,
        "INIntentDescriptionID": f"{name}-desc",
        "INIntentEligibleForWidgets": True,
        "INIntentIneligibleForSuggestions": True,
        "INIntentLastParameterTag": 2,
        "INIntentName": name,
        "INIntentParameters": [{
            "INIntentParameterConfigurable": True,
            "INIntentParameterDisplayName": param_label,
            "INIntentParameterDisplayNameID": f"{name}-slot",
            "INIntentParameterDisplayPriority": 1,
            "INIntentParameterEnumType": enum_name,
            "INIntentParameterEnumTypeNamespace": NS,
            "INIntentParameterMetadata": {
                "INIntentParameterMetadataDefaultValue": "one",
            },
            "INIntentParameterName": "slot",
            "INIntentParameterPromptDialogs": [
                {"INIntentParameterPromptDialogCustom": True, "INIntentParameterPromptDialogType": "Configuration"},
                {"INIntentParameterPromptDialogCustom": True, "INIntentParameterPromptDialogType": "Primary"},
            ],
            "INIntentParameterTag": 2,
            "INIntentParameterType": "Integer",
        }],
        "INIntentResponse": {
            "INIntentResponseCodes": [
                {"INIntentResponseCodeName": "success", "INIntentResponseCodeSuccess": True},
                {"INIntentResponseCodeName": "failure"},
            ],
        },
        "INIntentTitle": title,
        "INIntentTitleID": f"{name}-title",
        "INIntentType": "Custom",
        "INIntentVerb": "View",
    }


doc = {
    "INEnums": [enum("HabitSlot", "Habit"), enum("CountdownSlot", "Countdown")],
    "INIntentDefinitionModelVersion": "1.2",
    "INIntentDefinitionNamespace": NS,
    "INIntentDefinitionSystemVersion": "21A559",
    "INIntentDefinitionToolsBuildVersion": "13A233",
    "INIntentDefinitionToolsVersion": "13.0",
    "INIntents": [
        intent("DidI", "Did I", "Pick which habit this widget shows (order set in Still).", "HabitSlot", "Habit"),
        intent("Countdown", "Countdown", "Pick which countdown this widget shows.", "CountdownSlot", "Countdown"),
    ],
    "INTypes": [],
}

with open(sys.argv[1], "wb") as f:
    plistlib.dump(doc, f, fmt=plistlib.FMT_XML, sort_keys=True)
print("ok")
