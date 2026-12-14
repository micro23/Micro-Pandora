import QtQuick
import qs.Ui as Ui

Ui.Button {
  id: root
  Accessible.role: Accessible.Button
  Accessible.name: text || tooltipText
  Accessible.description: text && tooltipText !== text ? tooltipText : ""
  Accessible.onPressAction: if (root.enabled && root.visible) root.clicked()
}
