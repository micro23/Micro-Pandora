# Measure player performance and TV compatibility

`tvcheck` is an optional offline tool for the development computer. It reads local UTF-8 text files. The TV player and its build do not depend on Blood.

## Try the examples

Use Blood 0.0.25 from this directory. The files in `samples/` are synthetic.

```sh
blood test
blood check
blood lint
blood build -o tvcheck
./tvcheck samples/before.log samples/after.log
./tvcheck --prism samples/prism.log
```

The first comparison should show +5.0 FPS. The second should show a 4.08 ms median fullscreen mesh draw. Neither example represents a device measurement.

## Run the performance and compatibility suite

Run the following commands from this directory on macOS or Linux with Blood 0.0.25, JDK 17 and Python 3.11 or newer. The full run uses the pinned `tinytag` from [portable/requirements.txt](../../../requirements.txt), Android platform 35 and the pinned Chaquopy JAR in `portable/tv/deps`. Set `ANDROID_HOME` or `ANDROID_JAR`. If needed, prepare the JAR once with `bash ../../fetch.sh`. The policy-only run needs just Blood, the JDK and Python.

```sh
python3 run.py --compat-only
python3 run.py --save before.log
# Repeat with the changed app source and the same probes on the same machine.
python3 run.py --baseline before.log --save after.log
./tvcheck --bench before.log after.log
```

The runner compiles into a temporary folder. It neither starts the player nor deploys anything. The probes use synthetic data and call production code. Python collects each child process’s peak resident memory, CPU time and elapsed time using `wait4`. Blood checks the coverage and the measurements, then calculates medians, 95th percentiles and changes from the baseline. Invalid or incomplete captures return a nonzero status. Keep the same fixture versions and use fresh output names. A slowdown is reported so it can be investigated without treating host timing noise as a correctness failure.

| Workload | What one measurement covers |
| --- | --- |
| Audio | Average thread CPU time for one stereo spectrum transform at 44.1 or 48 kHz, or a silent 48 kHz input. The probe also checks pure tones, an impulse and silence. |
| Visualizers | Average thread CPU time to build and copy one frame of Spectrum, Mirror or Echo, split evenly between panel and fullscreen geometry. This excludes the GPU and display. Compare the geometry checksums on the same JDK. |
| Library | Thread CPU time for a full operation. The cases create 10,000 nested queue labels, discover 1,000 files, and index 1,000 overlapping entries. The files are synthetic fixtures, with no personal media. |
| Resources | Peak resident memory in KiB and whole-process CPU and elapsed time in ms, including setup, warm-up and validation. These describe test processes. Measure the installed player separately to establish its resource use. |
| Compatibility | Android API levels 24–37 × six ABI scenarios × four graphics states × two device profiles. Blood checks the selected update ABI, all 32 idle-install flag combinations, graphics fallback and direct presentation in fullscreen and panel mode. These 672 policy combinations include deliberately unsupported configurations. They do not certify a device or firmware. |

The suite output starts with `tvcheck 1` and contains the complete policy matrix, nine named measurements with at least 15 samples per case, and four resource records. The 95th percentile uses nearest rank. Use the same interpreter, SDK, hardware and workload for comparisons. Lower CPU time per operation can coexist with higher whole-process CPU time because setup and warm-up are counted separately.

For interleaved experiments, `./tvcheck --paired pairs.log` accepts the same `sample` records prefixed with `before ` or `after `. Use equal sample counts on each side. A host comparison covers all nine operations. A TV comparison covers the six audio and visual operations and includes one line `resource device PEAK_KIB CPU_US WALL_US` for the shared test process. Combined memory cannot be attributed to either build. Keep device logs outside Git.

## Compare two playbacks

Use the same TV, app resolution, effect, layout, music and display settings. Pick a fixed visualizer and keep playback running. Random can switch effects before ten complete windows finish. Avoid menu transitions, pauses and changes to lyrics. Check the model and serial for the intended ADB transport first.

Start a fresh, filtered capture after the effect settles. Set `TV_TRANSPORT` to the verified transport ID from `adb devices -l`. Keep captures outside the repository. This command preserves the device’s log buffer.

```sh
adb -t "${TV_TRANSPORT:?Choose a verified TV transport}" logcat -T 1 -v brief -s MicroField:I '*:S' > /tmp/visualizer-before.log
```

Stop with Ctrl+C after 35–40 seconds. Check that the first line belongs to this run. Repeat with the other build, saving to a separate file. Use one continuous segment in each file.

```sh
./tvcheck /tmp/visualizer-before.log /tmp/visualizer-after.log
```

The [TV renderer](../../Field.java) emits two kinds of samples. TextureView logs `Visualizer render` in FPS. The qualified direct SurfaceView path logs `Direct secure SurfaceView draw` in Hz. The tool requires ten windows per file and matching paths, resolutions, effects and layouts. It reports the arithmetic mean, lowest window rate and difference between rounded means. These rates describe app rendering. They cannot establish panel refresh or actual GPU time.

On builds through 1.4.83, inspect the startup log for `Prism mesh unavailable` before comparing Prism runs. Those builds can give the same label to both renderers. New diagnostics label the fallback `(single pass)`. The input files cannot establish TV identity, sample continuity or matching content.

## Measure Prism without opening the player

Use the [offscreen Prism test](../../README.md#prism-render-performance). Run the same probe on one verified TV per group with the same image, such as the project's `helpers/micro-pandora.png`. Save standard output from each invocation to a separate file. One complete file contains the GPU name followed by four timing rows.

```sh
./tvcheck --prism run1.log run2.log run3.log
```

Each row summarizes 19 draws after four warm-ups at 1920 × 1080. The mesh is the normal path. The single-pass shader is the fallback. The report takes the median of the per-run p50 values and separately the median of the per-run p90 values. Lower is better. Draws include `glFinish` and exclude playback, readback and the Android compositor. These measurements cannot predict playback FPS.

Use separate invocations for different devices, images or builds. The tool rejects incomplete probes and differing GPU names. Two TVs can have the same GPU name.

A valid report returns 0 even when performance declines. Invalid arguments, malformed measurements or incompatible captures return 2. File read failures are reported by the Blood runtime.
