pragma Singleton

import QtQuick
import Quickshell

QtObject {
  readonly property var values: JSON.parse(Quickshell.env("DESKTOP_SHELL_THEME_JSON") || "{}")

  readonly property color bgSolid: values.bgSolid
  readonly property color bgRaised: values.bgRaised
  readonly property color bgMuted: values.bgMuted
  readonly property color bgHover: values.bgHover
  readonly property color bgHoverAlt: values.bgHoverAlt
  readonly property color bgToast: values.bgToast
  readonly property color selectedBg: values.selectedBg

  readonly property color textPrimary: values.textPrimary
  readonly property color textSecondary: values.textSecondary
  readonly property color textMuted: values.textMuted
  readonly property color textDisabled: values.textDisabled
  readonly property color textOnAccent: values.textOnAccent

  readonly property color iconPrimary: textPrimary
  readonly property color iconSecondary: textSecondary
  readonly property color iconMuted: textMuted
  readonly property color iconAccent: accent

  readonly property color accent: values.accent
  readonly property color accentHover: values.accentHover
  readonly property color info: values.info
  readonly property color special: values.special
  readonly property color resource: values.resource
  readonly property color utility: values.utility
  readonly property color success: values.success
  readonly property color warning: values.warning
  readonly property color caution: values.caution
  readonly property color danger: values.danger
  readonly property color dangerStrong: values.dangerStrong

  readonly property color surfaceScrim: values.surfaceScrim
  readonly property color surface: values.surface
  readonly property color surfaceRaised: values.surfaceRaised
  readonly property color surfaceSoft: values.surfaceSoft
  readonly property color surfaceHover: values.surfaceHover
  readonly property color surfaceMuted: values.surfaceMuted
  readonly property color surfaceMutedHover: values.surfaceMutedHover
  readonly property color surfaceAccent: values.surfaceAccent
  readonly property color surfaceToast: values.surfaceToast

  readonly property color border: values.border
  readonly property color borderMuted: values.borderMuted
  readonly property color borderSubtle: values.borderSubtle
  readonly property string fontFamily: values.fontFamily
  readonly property string uiFontFamily: values.uiFontFamily
  readonly property int groupRadius: 14
  readonly property int controlRadius: 6
  readonly property int barPopoverGap: 2
}
