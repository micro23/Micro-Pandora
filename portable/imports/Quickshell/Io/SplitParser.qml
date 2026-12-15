import QtQml

QtObject {
  property string splitMarker: "\n"
  signal read(string line)
}
