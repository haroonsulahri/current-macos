import Foundation

func checkHeat() throws {
  precondition(Thermometer.code("Tp00") == 0x5470_3030)
  precondition([Double.nan, Double.infinity, -1, 0, 41, 999].filter(HeatReading.valid) == [41])
  let old = try JSONDecoder().decode(
    Minute.self, from: Data(#"{"id":1,"measures":["CPU",{"sum":21,"count":1,"peak":21}]}"#.utf8))
  precondition(old.measures[.cpu]?.mean == 21 && old.measures[.cpuHeat] == nil)
  var minute = Minute(id: 2)
  var reading = Reading()
  reading.heat = HeatReading(
    state: "Normal", cpu: [34, 47], gpu: [39, 41], battery: [25.2, 25], storage: [29.1],
    fans: [0, 1300])
  minute.record(reading)
  reading.heat.cpu = [40, 45]
  reading.heat.gpu = []
  minute.record(reading)
  let saved = try JSONEncoder().encode(minute)
  let restored = try JSONDecoder().decode(Minute.self, from: saved)
  precondition(restored.measures[.cpuHeat]?.mean == 46 && restored.measures[.cpuHeat]?.peak == 47)
  precondition(restored.measures[.gpuHeat]?.count == 1 && restored.measures[.gpuHeat]?.mean == 41)
  precondition(
    restored.measures[.cellHeat]?.mean == 25.2 && restored.measures[.driveHeat]?.mean == 29.1)
  precondition(
    reading.heat.fanText.contains("0 RPM") && HeatReading().fanText.contains("unavailable"))
  precondition(!Trigger.heat.condition(reading, Limits()))
  print("PASS  Sensor filtering, fan states, thermal history, missing samples and legacy history")
}
