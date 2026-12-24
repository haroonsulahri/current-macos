import Foundation

func checkTaskActivity() {
  var main = Job(
    pid: 100, parent: 1, uid: 501, nice: 0, state: "S", cpu: 10, ram: 1000,
    path: "/Applications/Demo.app/Contents/MacOS/Demo", start: 101)
  var helper = main
  helper.pid = 101
  helper.path = "/Applications/Demo.app/Contents/Frameworks/Worker.app/Contents/MacOS/Worker"
  helper.cpu = 20
  helper.down = 25
  helper.ram = 450
  var other = main
  other.pid = 102
  other.path = "/Applications/Other.app/Contents/MacOS/Other"
  other.ram = 2200
  other.down = 12
  var vm = main
  vm.pid = 103
  vm.path = "VirtualMachine"
  vm.vm = "example"
  vm.project = "example"
  var host = vm
  host.pid = 104
  host.path = "limactl"
  host.vm = ""
  var project = host
  project.pid = 105
  project.path = "php"
  project.ports = ["9001"]
  let jobs = [main, helper, other, host, vm, project]
  let all = AppGroup.make(jobs, query: "", sort: 1, ascending: false)
  precondition(all.count == 4 && all[0].name == "Other" && all[1].kind == "Lima environment")
  let match = AppGroup.make(jobs, query: "Worker", sort: 0, ascending: false)
  precondition(
    match.count == 1 && match[0].members.count == 2 && match[0].values == [30, 1450, 25, nil, nil])
  precondition(
    AppGroup.make(jobs, query: "9001", sort: 1, ascending: false).first?.kind == "Local project")
  precondition(AppGroup.make(jobs, query: "", sort: 2, ascending: true).first?.name == "Other")
  var timeline = TaskSeries()
  var r = Reading()
  r.jobs = jobs
  timeline.append(r)
  precondition(timeline.points(for: main, metric: 2).isEmpty)
  precondition(timeline.points(for: helper, metric: 2).first?.value == 25)
  r.sampled.addTimeInterval(5)
  r.external = false
  main.start += 1
  r.jobs = [main, helper]
  timeline.append(r)
  precondition(timeline.points(for: main, metric: 0).count == 1)
  precondition(timeline.points(for: helper, metric: 2).map(\.group) == [0, 1])
  precondition(timeline.points(for: helper, metric: 0).map(\.group) == [0, 0])
  r.sampled.addTimeInterval(301)
  timeline.append(r)
  precondition(timeline.frames.count == 1)
  let store = Insights()
  store.record(r)
  store.clear()
  precondition(store.tasks.frames.isEmpty)
  print(
    "PASS  App helpers, project and VM separation, totals, PID reuse, missing data, expiry and clear"
  )
}
