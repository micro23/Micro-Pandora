pragma Singleton
import QtQuick

QtObject {
  function flat(color, width) { return {color, width} }
  function none() { return flat("transparent", 0) }
  function top(spec) { return spec ? spec.width : 0 }
  function right(spec) { return top(spec) }
  function bottom(spec) { return top(spec) }
  function left(spec) { return top(spec) }
  function controlHasWidth(state) { return state !== "selected" }
  function localOrSurfaceSpec(section, key, local, fallback, width) { return flat(local || fallback, width) }
  function controlSpec(state, foreground, accent) {
    if (state === "selected") return none()
    return flat(Util.alpha(foreground, state === "normal" ? 0.4 : 0.25), 1)
  }
}
