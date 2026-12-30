## Condense game process samples without treating individual frames as trials.
import std/[os, json, tables]
import benchmark_lock

proc numbers(node: JsonNode): seq[float64] =
  for value in node: result.add(value.getFloat)

proc mean(values: seq[float64]): float64 =
  for value in values: result += value
  if values.len > 0: result /= values.len.float64

doAssert paramCount() == 2, "RAW_GAMES_JSON SUMMARY_JSON"
let input = parseFile(paramStr(1))
var output = %*{"rawResults": absolutePath(paramStr(1)), "games": []}
for game in input:
  var row = %*{"game": game["name"], "sourcesUnchanged": game["sourcesUnchanged"],
    "sources": game["sources"], "runs": [], "policies": {}}
  var baseline: seq[string]
  var traces = initTable[string, seq[string]]()
  var loads, startups, firsts, frameMeans, frameMedians, initial = initTable[string, seq[float64]]()
  for run in game["runs"]:
    if not run["ok"].getBool:
      row["runs"].add(run)
      continue
    let mode = run["policy"].getStr
    let frames = numbers(run["frameNs"])
    let allFrames = numbers(run["allFrameNs"])
    var setupNs = 0.0
    for i in 0..<min(allFrames.len, run["warmup"].getInt + 1): setupNs += allFrames[i]
    let trace = run["traceSha1"].getStr
    if mode == "off": baseline.add(trace)
    traces.mgetOrPut(mode, @[]).add(trace)
    loads.mgetOrPut(mode, @[]).add(run["loadNs"].getFloat)
    startups.mgetOrPut(mode, @[]).add(run["startupNs"].getFloat)
    firsts.mgetOrPut(mode, @[]).add(run["firstFrameNs"].getFloat)
    frameMeans.mgetOrPut(mode, @[]).add(mean(frames))
    frameMedians.mgetOrPut(mode, @[]).add(summarize(frames).median)
    initial.mgetOrPut(mode, @[]).add(setupNs)
    row["runs"].add(%*{"policy": mode, "scenario": run["scenario"], "ok": true,
      "loadNs": run["loadNs"], "startupNs": run["startupNs"],
      "firstFrameNs": run["firstFrameNs"], "warmup": run["warmup"], "frames": frames.len,
      "initialScriptNs": setupNs, "meanFrameNs": mean(frames),
      "frameTiming": summaryJson(summarize(frames)), "traceSha1": trace,
      "lastDrawCommands": run["lastDrawCommands"], "totalDrawCommands": run["totalDrawCommands"],
      "lastCanvasLabels": run["lastCanvasLabels"]})
  var stable = baseline.len > 0
  for trace in baseline:
    if trace != baseline[0]: stable = false
  row["scalarTraceStable"] = %stable
  for mode, samples in startups:
    var matches = stable
    for trace in traces[mode]:
      if baseline.len == 0 or trace != baseline[0]: matches = false
    row["policies"][mode] = %*{"processes": samples.len,
      "loadNs": summaryJson(summarize(loads[mode])),
      "startupNs": summaryJson(summarize(samples)),
      "firstFrameNs": summaryJson(summarize(firsts[mode])),
      "initialScriptNs": summaryJson(summarize(initial[mode])),
      "meanFrameNs": summaryJson(summarize(frameMeans[mode])),
      "medianFrameNs": summaryJson(summarize(frameMedians[mode])),
      "tracesMatchScalar": matches}
  output["games"].add(row)
writeFile(paramStr(2), pretty(output) & "\n")
for game in output["games"]:
  echo game["game"].getStr, " sources=", game["sourcesUnchanged"],
    " scalarTraceStable=", game["scalarTraceStable"]
  for mode, stats in game["policies"]:
    echo "  ", mode, ": startup ", formatFixed(stats["startupNs"]["median"].getFloat / 1e6, 2),
      " ms, initial script ", formatFixed(stats["initialScriptNs"]["median"].getFloat / 1e6, 3),
      " ms, mean CPU frame ", formatFixed(stats["meanFrameNs"]["median"].getFloat / 1e6, 4),
      " ms, trace=", stats["tracesMatchScalar"]
