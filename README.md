# MiniLLM

MiniLLM is a native LLM library and chat application for MiniLang. It also
supports [local image and speech generation](#local-image-and-speech-generation).
Building MiniLLM requires a separate [MiniLangCompilerML](https://github.com/MiniLangProject/MiniLangCompilerML)
checkout with the MiniLang 1.3.37 toolchain. On Windows, point to that checkout with `MINILANG_HOME` or
`-CompilerRoot`. The build script assembles the MiniLang standard library and
the MiniLLM modules under `build/imports/`, a Git-ignored directory. The JSON
reader uses `std.json` from the compiler checkout.

| Directory | Contents |
| --- | --- |
| `std/` | MiniLang modules for models, chat, agents, permissions, extensions, projects, settings, and downloads |
| `apps/` | Windows desktop chat and terminal chat in MiniLang |
| `model-plugins/` | Loaders, generation hooks, and model download catalogs |
| `scripts/` | Build, launch, and test scripts for Windows and Linux |
| `examples/` | Example configurations |
| `modules/` | A native MiniLang agent module example |
| `tests/` | LLM integration tests |

`std.llm` reads GGUF files and runs models in the MiniLang process. The
tokenizer, portable CPU decoder, and sampling are implemented in MiniLang. Vulkan
kernels are generated as SPIR-V from MiniLang. CUDA and OpenCL share GPU
kernels that MiniLang loads and executes through the drivers. Windows and
Linux use system libraries to read images and audio.

`std.llm_chat` provides chat, agents, and tool calls. Tool handlers and
optional approval callbacks are MiniLang functions.

## Backends

Windows x64 builds the CLI and GUI into `build/windows-x64`. Linux x64
builds the CLI into `build/linux-x64`. Both distributions include CPU,
Vulkan, CUDA and OpenCL. The bundled driver bridge loads GPU libraries on
demand, and CPU chat runs without GPU drivers. Keep `MiniLLMDrivers.dll`
or `libminillm_drivers.so`, the CPU kernel library when present, and
`model-plugins/` beside the executable.

| Backend | Runtime requirement |
| --- | --- |
| CPU | A supported GGUF model |
| Vulkan | Vulkan loader and a compute-capable driver |
| CUDA | NVIDIA driver supporting the embedded PTX |
| OpenCL | OpenCL ICD with a GPU and an OpenCL C 1.2 compiler |

```powershell
.\scripts\windows\build.ps1 -NvrtcBin 'C:\path\to\CUDA-12\bin'
```

```bash
MINILLM_NVRTC_LIB=/path/to/cuda-12/lib64 bash scripts/linux/build.sh
```

On Windows x64 the build looks for the Visual Studio x64 assembler and
linker. If available, it builds `MiniLLMCpu.dll` with no C runtime dependency.
Keep this library beside the executable. Use `-PortableCpu` to build without
it. A client compiling MiniLLM directly can call
`scripts/windows/build-cpu-kernels.ps1 -Output <executable-directory>`
before compiling with `-DMLLM_CPU_AVX2=1`.

The CLI reports `cpu-avx2` for accelerated dense Qwen3.5 text inference
on CPUs with AVX2, FMA, F16C and OS support for YMM state. The decoder
uses FP32 activations, reuses each unpacked weight row across a batch,
and saves up to four recurrent checkpoints at 32-token boundaries.
It supports aligned Q4_K, Q5_K, Q6_K, Q8_0 and F32 projections. Other
formats, projectors, incompatible CPUs, and Linux use the portable CPU path
when CPU inference is selected. FP32 rounding can change token choices
compared with the scalar double-precision implementation.

The unified build uses CUDA 12 NVRTC to compile PTX and embeds it in the
executables. Set the target with `-CudaArchitecture` on Windows or
`MLLM_CUDA_ARCH` on Linux. The default is `compute_52`. On Windows the build
also looks for NVRTC in the `bin` directory under `CUDA_PATH`. OpenCL compiles
its kernels through the installed driver when a model is loaded.

Run `MiniLLCli --devices` for names and device IDs. Select a backend with
`--backend auto|cpu|vulkan|cuda|opencl` or a concrete GPU with
`--device vulkan:0`. The same options are available as `backend` and
`device` in JSON or XML and under **Settings → Advanced → Execution device**
in the GUI. The driver assigns device order, which can change after driver
or hardware changes. Existing setups can still use `MINILLM_GPU_DEVICE`
to select a backend-specific ordinal.

Automatic prefers discrete GPUs and tries suitable devices. It reports the
reason when it falls back to CPU. Setting `requireGpu=true` or supplying a
projector requires a compatible GPU. A concrete device selection reports
an error if initialization fails. Local image and speech generation
requires OpenCL. Model architecture, projector and context size can restrict
the usable execution paths.

All GPU backends share the decoder plan and keep GGUF weights, the KV cache,
batched prefill, and token selection on the GPU when running the full decoder
graph. Vulkan uses packed integer dot products on supported devices. CUDA uses
warp reductions and caches the greedy decode launch sequence in the driver.
OpenCL binds decoder kernel arguments when building the plan. For CPU
projections, `threads=0` uses the available logical processors to select up
to eight workers, and `threads=1` runs on the calling thread. Higher values
set the worker count explicitly.

## Desktop chat

MiniLLMGui is a native Windows x64 application built with MiniGui. It offers GGUF model and
projector selection, GPU and CPU modes, generation settings, image, audio,
and file attachments, chat history, save and load, and a stop button. A
MiniLang worker streams generated text and tool events into the window.
Load settings from JSON or XML.

The desktop build uses the MiniGui 0.3.0 or newer source in its system-only
configuration. Clone MiniGui beside MiniLLM, set `MINIGUI_HOME` to the MiniGui
checkout, or pass `-MiniGuiRoot` to `scripts/windows/build.ps1` or
`scripts/windows/test.ps1`. [MiniGui](https://github.com/MiniLangProject/MiniGui)

The sidebar groups chats by project and lets you search their titles. You
can switch chats, keep separate drafts, and submit another message while a
response is streaming. MiniLLM processes requests in order through a single
inference queue. Each response goes to the originating chat. Stop cancels the
selected chat's running or queued request.

Open **Settings** at the bottom right. The sidebar gives you four sections:
**General**, **Model profiles**, **Model catalog**, and **Tools and permissions**.
In **General**, use **Language** to switch between **English** and **Deutsch**.
English is the default. The interface updates immediately and remembers your
language when you reopen the app.
In **Model profiles**, choose a local GGUF, a remote API, or browse the catalog.
Set the system prompt and response length on **Basics**. Use **Advanced** for
execution backend, context size, sampling, and Qwen3.5 reasoning. The path
toggle shows the full paths of the model and its projector for editing or copying.
Use **Default for new chats** and save the profile to change the default.
Existing chats remember their profile. **Tools and permissions** shows whether
its settings apply to the selected chat or to new chats by default. The chat
header shows the last response's token rate when the model provides token counts.

Use **Response display** in **General** to stream replies live or show them
once they are complete. MiniLLM saves your choice for new requests with both
local and remote models.

To serve the desktop's local text models to other applications, open
**Settings → General**, choose a port, and select **Start server**.
The field below the button displays the API base URL. See [OpenAI-compatible
server](#openai-compatible-server) for client setup.

For a **Remote** profile, enter an OpenAI-compatible Chat Completions base
URL and the provider's model ID. Use `https://api.openai.com/v1` for OpenAI
or `http://localhost:11434/v1` for a local Ollama server. Enter an API key in
the profile or set the name of the environment variable that contains it.
Windows DPAPI encrypts keys entered in the editor for the current Windows
user. Remote profiles stream text and can include excerpts from attached
text files. Image and audio input require a local profile. The chosen remote
server receives the chat history and any excerpts included with the message.
Turn off token statistics if the server doesn't accept streaming usage requests.

Remote models that support function tools in streamed Chat Completions can
also use locally executed tools. In **Tools and permissions**, enable the
desired plugins and select **Send tool data to provider** for that chat.
MiniLLM sends the available tool descriptions and the results of tool calls
to the configured provider. Tool sharing is off by default. When sharing or
a group is disabled, MiniLLM omits its saved tool calls and results from new
remote requests. Providers that only support tools through the Responses API
need a Chat Completions gateway that implements streaming tool calls.

The model catalog searches public GGUF repositories on Hugging Face and
ModelScope. Choose the source, sort by downloads or recent updates, then
select a repository to list its standalone
GGUF variants and their download sizes. You can select an optional projector
from the same repository. The **Local models** view lists installed files
and lets you enter a Hugging Face repository and filename directly.
Use **Check model** to read the GGUF index first. The preview shows
the architecture, tensor formats, compatibility notes, known reference tests,
and estimated VRAM for full offload at the selected context size. A separate
action starts the full download. An optional projector from the same
repository can be checked and downloaded with the model. Downloads run
through WinHTTP in the MiniLang application, report progress, and support
cancellation. Completed downloads move from the temporary `.part` file into
place after GGUF header validation.

On Windows, Hugging Face models live under
`%APPDATA%\MiniLLM\Models\<author>--<repository>`. ModelScope models live under
`%APPDATA%\MiniLLM\Models\ModelScope\<author>--<repository>`.
Both sources appear in **Local models** and can be selected for a profile.
The native Vulkan decoder supports the LFM2 350M, Qwen3-VL MoE 30B,
Qwen3 Next 80B and Llama 4 Scout presets. The MoE decoders load the selected
experts on demand. An SSD helps shorten prompt processing for these models.

The GUI saves profiles and the default selection in
`%APPDATA%\MiniLLM\model-profiles.json`. It can import the previous
`settings.json` as a profile on first use. The workspace index lives in
`%APPDATA%\MiniLLM\workspace.json`, chat files in `Chats/`, and project memory
in `Projects/<ID>/memory.md`.

Right-click a chat or press Shift+F10 to open, rename, export, move, or delete
it. Deletion requires confirmation. Select **No project** in the move menu to
remove the project assignment. Moving a chat preserves its history and
permissions.

A project links a selected directory. Use the permissions tab to enable
plugins for the active chat. With no chat selected, the tab sets defaults for
new chats. Saved changes apply when the next request starts. The built-in groups are:

- **Web research** searches public sources and extracts text from URLs found
  during the current request. Set `TAVILY_API_KEY` in the GUI's environment
  before launch. The search service receives search terms and selected source URLs.
- **Project files and memory** provides the existing folder and chat-context
  tools with their individual read/write permissions.
- **Agentic project work** records work plans, previews and applies exact
  text replacements, and checks project files for valid JSON or literal text.
  File actions also require the corresponding project-file permissions.

Existing profiles keep their project-file settings. By default, the agent can
list and read project files, search other saved
chats in the project, and read project memory. Enable write access separately.
The available project tools are `list_project_files`, `read_project_file`,
`write_project_file`, `search_project_chats`, `read_project_memory`, and
`write_project_memory`.

Additional directories outside a project can be granted read or read/write
access individually. The tools for these directories are `list_allowed_files`,
`read_allowed_file`, and `write_allowed_file`. The model sees only the tools
enabled for its chat. MiniLLM canonicalizes paths and confines file operations
to the selected directories. File operations are limited to 64 KB, directory
listings to 100 entries, and project memory to 16 KB.

Use the modules tab to install native MiniLang programs from a `module.json`
manifest. The manifest declares an executable and its tools. Enable each
installed tool for the chat before the model can call it. The host gives the
executable two file paths. The request file contains a JSON object such as
`{"tool":"...","arguments":{...}}`. The response file contains
`{"result":"..."}` or `{"error":"..."}`. The host limits execution time and
response size. The [text analysis example](modules/text_stats/) includes the
manifest and MiniLang source.

Module executables inherit the current Windows user's permissions. Chat
permissions control which tools the model can call. Install modules from
sources you trust. Grants apply to a particular installed revision and tool.
Approve tools again after reinstalling their module or upgrading from older,
unversioned grants.

The built-in downloader supports publicly accessible Hugging Face repositories.
For protected repositories, download through an authorized Hugging Face session
and open the GGUF file from disk. Downloads are cached by source, repository,
and revision. Models downloaded by older versions remain visible in the list
of installed models.

Pass a model path at startup to load it immediately. Press Enter to send a
message and Shift+Enter to insert a line break. The settings drawer also
controls GPU layers, batch size, threads, top-k, top-p, seed, repeat penalty,
timeout, stop sequences separated by `|`, context overflow, the tool call limit,
and summary length. These values take effect when the model is loaded.

For image or audio input, load the matching projector with the model. The GUI
checks model capabilities before opening the attachment picker. The buttons
beneath the input add an image, audio, or a file to the next message. The
filename and preview appear above the input before sending.

Images appear inline in the conversation. Audio and other files appear as file
cards. Images selected through the file picker also receive a preview. The
GUI recreates previews from the original file paths when reopening a saved
chat. Keep the source files at those paths. For regular files, the model
receives the first 10 KB of readable UTF-8 text. For binary files, it receives
the filename and a note about the file contents. New messages and response
chunks scroll the history to the end.
Completed responses and saved chats display formatted Markdown tables, headings,
emphasis, lists, and code.

```powershell
.\scripts\windows\MiniLLMGui.ps1
.\scripts\windows\MiniLLMGui.ps1 -DownloadTestModel
.\scripts\windows\MiniLLMGui.ps1 -ModelPath C:\models\my-model.gguf
```

[MiniLLMGui.ml](apps/MiniLLMGui.ml) is built for the Windows subsystem. Create
a profile to select a compatible model. The demo tool option enables the
MiniLang `add_numbers` example for that chat. The Vulkan build is the Windows
default. Use `-CpuOnly` for CPU text inference.

Run `scripts/windows/test.ps1 -WithMedia` for optional GPU and media checks.
Use `-WithHubDownload` to exercise the live downloader with a small public
GGUF file.

## Dictation and voice chat

The Windows app uses **Qwen3-ASR** for local microphone transcription. In
**Settings → General → Speech input**, select the ASR GGUF and its
matching audio projector. The app also finds the Qwen3-ASR 0.6B Q8_0 pair
downloaded from the built-in Hugging Face model preset. Qwen3-ASR requires a compatible GPU.

For live text as you speak, run `scripts/windows/install-nemotron.ps1` once,
then select **Nemotron 3.5 · Live** under **Settings → General → Speech input**.
The desktop app runs the multilingual INT8 160 ms model with sherpa-onnx
on the CPU from `%APPDATA%\MiniLLM\Speech\Nemotron`. Nemotron detects
the spoken language automatically, including German and English.

- Qwen3-ASR stays ready for up to 60 seconds of idle time. A chat or generation
  job releases its GPU memory.
- **Diktieren** records from the Windows default microphone. Click **Fertig**
  to append the transcript to your draft, where you can edit it before sending.
- **Sprachchat** uses the selected text model. Start with an empty composer,
  speak, and click **Fertig**. MiniLLM sends the transcript and uses Fish Audio
  Drama 3 to read complete sentences as the reply arrives. If the models need
  the GPU in sequence, MiniLLM reads the completed reply. Set up Drama 3 as
  described below.
- **Stop** cancels the recording or active turn. Each recording ends after
  at most 30 seconds. Audio is held in memory. An online chat profile
  receives the transcribed text.

With Nemotron, the composer shows partial text during both kinds of recording.
**Fertig** finalizes the text and **Stop** restores the original draft.

The Windows and Linux GPU CLIs can transcribe a file with the same model and
projector.

```text
MiniLLCli --transcribe recording.wav --model Qwen3-ASR-0.6B-Q8_0.gguf --projector mmproj-Qwen3-ASR-0.6B-Q8_0.gguf
```

## Local image and speech generation

Choose **+ Neuer Chat** and use the **Modell** selector at the lower left. For an
image, describe a scene. For speech, type the words you want to hear. Select
**Erzeugen** or press Enter. Each message is an independent request. The
generator only receives that message. Chat history, tools and attachments
stay out of the request. You can use **Stop** to cancel it.

For Drama 3 the Windows app enables **Live vorlesen** by default. Audio
starts on the default output device as soon as the first audible block is
ready. Clear the checkbox before sending to generate a WAV silently.
**Stop** cancels generation and playback. If the file has already been
saved, **Stop** ends playback and keeps the recording.

Choose **Settings → General → Speech output · Fish Audio Drama 3**
to set the voice for speech files and chat replies. MiniLLM remembers the
selection across restarts. **Voice 1 · Clear** (default), **Voice 2 · Deep**
and **Voice 3 · Calm** each use a built-in synthetic speaker reference.
Intonation can vary with the text. **Random voice** skips the reference.

In a text chat, click **Read aloud** by the input field to hear the last
assistant reply. Enable **Read replies aloud automatically** to read each
new reply once it finishes. Also check **Start with the first sentence** to
start speech as soon as the first sentence is complete. Both settings
are saved and apply from the next question. The text display setting
is independent. **Stop** interrupts the active turn and audio playback.

In this mode, MiniLLM prepares the voice in parallel with the chat model
and sends complete sentences to Drama 3 while text is still arriving.
An unfinished last sentence is read when the reply ends. Short answers
can finish before the first sound, particularly while loading the voice.
If the two models cannot fit together, MiniLLM can unload the local
chat model after the reply and then start speech. It never replays an
already audible beginning as part of this fallback. Reading skips fenced
code and creates neither a new chat message nor a WAV file.

| CLI ID | Desktop model | Installed weights | Output |
| --- | --- | --- | --- |
| `sd35` | [Stable Diffusion 3.5](https://stability.ai/news-updates/introducing-stable-diffusion-3-5) Medium | [Checkpoint with both CLIPs and T5](https://huggingface.co/Comfy-Org/stable-diffusion-3.5-fp8), 11.6 GB | PNG, 28 steps |
| `sd35-int8` | SD 3.5 Medium INT8 | Same files as `sd35`, no extra download | PNG, 28 steps, NVIDIA only |
| `flux3` | [FLUX 3 Image Klein](https://huggingface.co/black-forest-labs/flux-3-image-klein) | [Distilled Q4_0](https://huggingface.co/leejet/flux-3-image-klein-GGUF), Qwen3-VL 4B and FLUX.2 VAE, 6.3 GB total | PNG, 16 steps |
| `flux3-int8` | FLUX 3 Image Klein INT8 | [Distilled Q8_0](https://huggingface.co/leejet/flux-3-image-klein-GGUF), same Qwen3-VL and VAE as `flux3`, 9.0 GB total | PNG, 16 steps, NVIDIA only |
| `drama3` | [Fish Audio Drama 3](https://huggingface.co/fishaudio/drama-3) | [Q8 backbone and Q2_K experts with codec](https://huggingface.co/Jmica/Drama-3-GGUF), 17.1 GB | WAV, 44.1 kHz |

### Setup

MiniLLM runs the models in the application process. MiniLang handles text
encoding, sampling, model execution, decoding and file output. A GPU build
uses the existing MiniLang OpenCL driver and [arithmetic kernels](kernels/generation.cl)
for generation, including when chat uses Vulkan or CUDA. Install a 64-bit
OpenCL loader and the GPU vendor's OpenCL driver. The Windows desktop app
downloads [weights and tokenizer data](scripts/generators.csv) under
**Settings → Model catalog → Setup**. Pick a generator to see its required
files and download the missing ones. The app checks SHA-256 before making a
download available and keeps partial files for the next attempt.

On Windows, the CLI provides the same download with
`MiniLLCli --setup-generator flux3`. The setup scripts remain available
for batch installs. The `all` script option also downloads the optional
FLUX INT8 weights, for about 41 GB in total. Review each model's license before use.

```powershell
.\build\windows-x64\MiniLLCli.exe --check-generators
.\scripts\windows\setup-generators.ps1 -Model all
.\build\windows-x64\MiniLLCli.exe --list-generators
```

```bash
# Ubuntu x86_64 with curl, ocl-icd-libopencl1 and a GPU OpenCL driver
MLLM_BACKEND=opencl bash scripts/linux/build.sh
build/linux-x64-opencl/MiniLLCli --check-generators
bash scripts/linux/setup-generators.sh all
build/linux-x64-opencl/MiniLLCli --list-generators
```

By default, the scripts install into `build/generators/` in a checkout or
`generators/` beside the packaged executables. To use another directory,
set `MINILLM_GENERATORS` before setup and when starting MiniLLM. Generation
works offline after setup. The desktop queue releases the current chat model
first to free VRAM. For consecutive image variants at the same size and
with the same model, MiniLLM can retain the weights across prompt changes
on GPUs reporting at least 15 GiB. With an unchanged prompt, it can reuse
the weights and text encoding on GPUs reporting at least 12 GiB. For Drama 3,
GPUs reporting at least 15 GiB can reuse the loaded model for different texts
and seeds. The desktop releases the session after 60 seconds of inactivity,
before loading a chat model, on an incompatible request or when closing the app.

On a new PC, run `--check-generators` before downloading the weights. This
compiles the image kernels and verifies a small matrix product. It reports
the GPU, available compute path, total memory and single allocation limit.
It does not load any models or check how much memory is free. The default
Windows build also needs a Vulkan loader. Use the OpenCL build if necessary.
The portable FP32 path requires a GPU with an OpenCL C 1.2 compiler and
workgroups of 256 threads. It ran both image models on the integrated AMD
Radeon in a Ryzen 9 9900X. Integrated GPUs may report shared system RAM
and can take much longer. Other devices, including Intel Arc and older
NVIDIA GPUs, need a compatible driver and sufficient memory. For 1024² the
activation buffer alone can use about 2.9 GiB in one allocation. Start with
smaller images on constrained devices. A 16 GB dedicated GPU is a practical
starting point for running all three models individually at default settings.

Desktop results live in `%APPDATA%\MiniLLM\Generated`. Images appear inline.
**Letzte Datei öffnen** opens the latest result in your default viewer or
player. **Ordner** shows all results. Chats and exports store paths to these
files. Keep the originals when moving or backing up chats.

The model picker at the lower left lists local profiles with readable GGUF
files and compatible backends, configured remote profiles, and generators
whose weights and OpenCL device are available. Reopen the picker after
installing files to refresh it. A remote server can still be offline, and a
model can still fail if GPU memory runs out during a request.

For image generators, set **Breite** and **Höhe** beside **Erzeugen**. Enable
**Mosaik** and choose 1–4 columns and 1–4 rows to render a larger image from
text. MiniLLM first generates one base image for the whole composition, then
adds details from independently generated tiles. Each tile uses the selected
size. Adjacent tiles overlap by 64 pixels; MiniLLM blends their details and
saves one PNG. For example, four 512-pixel
tiles in a 2 × 2 layout produce a 960 × 960 image. Tiles are generated
independently, so object placement and perspective may not align perfectly
across their boundaries. Start with 2 × 2 and a small tile size on a 4 GB GPU.

### Command line and MiniLang

```powershell
.\build\windows-x64\MiniLLCli.exe --generate flux3 --prompt "A timber lighthouse on a rocky Baltic island at sunset, gouache poster, deep blue sea" --output coast.png --seed 23 --count 4
.\build\windows-x64\MiniLLCli.exe --generate flux3 --prompt "A timber lighthouse on a rocky Baltic island at sunset" --width 512 --height 512 --steps 8 --mosaic-columns 2 --mosaic-rows 2 --output coast-mosaic.png
.\build\windows-x64\MiniLLCli.exe --generate sd35 --prompt "A fox asleep in a snowy forest" --width 1152 --height 768 --output fox.png
.\build\windows-x64\MiniLLCli.exe --generate drama3 --prompt "Guten Morgen! [laughs] Die Sonne scheint." --output guten-morgen.wav
```

Use the same arguments with the Linux binary. Supply a new path in an
existing directory. MiniLLM checks the output header before moving the
temporary file into place. A fixed `--seed` requests repeatable sampling.
For images, `--count 4` writes `coast.png`, `coast-2.png`, `coast-3.png`
and `coast-4.png` in sequence. A specified seed increments for each variant.
Each image has its own timer and deadline. Exiting the CLI frees the cache.
`--timeout-ms 0` disables the job deadline. The default `--backend auto`
selects an OpenCL GPU. You can also pass `--backend opencl` and set
`MINILLM_GPU_DEVICE` to a zero-based OpenCL GPU index. Stop and timeout are
checked between operations. Already submitted GPU work can take time to drain.

Images default to 1024 × 1024. Use multiples of 16 from 256 to 2048 for
each side. Use `--steps` for 1–100 SD steps or 4–16 FLUX steps. A first
test at `--width 512 --height 512 --steps 8` reduces runtime and VRAM use.
Above 1,048,576 pixels the VAE decodes overlapping tiles. Large images may
show seams or exceed device memory. FLUX accepts up to 1024 text tokens
including the chat template. SD uses up to 75 CLIP and 255 T5 prompt tokens.

On NVIDIA GPUs with compute capability 8.0 or higher, MiniLLM tries a
Tensor Core path for image generation. It uses FP16 operands with FP32
accumulators for supported projections and image attention. The text
encoders retain the original arithmetic. The OpenCL driver compiles the
kernels at runtime and falls back to the portable program if compilation
fails. No CUDA toolkit or additional runtime is required. Rounding can
change pixels even with the same seed. Set `MINILLM_GENERATION_FP32=1`
before launching the CLI or desktop app to use the original FP32 kernels.

#### Optional INT8 for Stable Diffusion and FLUX

Both variants require an NVIDIA GPU with compute capability 8.0 or higher,
an OpenCL driver supporting integer Tensor Core instructions and enough
free VRAM. An explicit INT8 request fails if those instructions are unavailable.
Use `sd35` or `flux3` on other devices or with `MINILLM_GENERATION_FP32=1`.

Select **SD 3.5 Medium INT8** in a new desktop chat or use
the CLI. Both SD variants use the same checkpoint. Skip setup if `sd35`
is installed. On Linux use `bash scripts/linux/setup-generators.sh sd35-int8`.

```powershell
.\scripts\windows\setup-generators.ps1 -Model sd35-int8
.\build\windows-x64\MiniLLCli.exe --generate sd35-int8 --prompt "A red lighthouse at sunset" --seed 42 --count 4 --output coast.png
```

The [MiniLang transformer](std/llm_image_int8.ml) quantizes the SD attention
and feed-forward projections on first use. It keeps an FP32 scale and bias
per output channel, quantizes activations per token and accumulates in INT32.
The text encoders, modulation and output head keep their usual precision.
Details may differ at the same seed. To reproduce the [RTX 5080 results](benchmarks/rtx-5080-sd35-int8.md)
run `scripts/windows/benchmark-image-int8.ps1 -Model sd35 -Steps 30`
or pass `-Steps 28` for the MiniLLM default.

Select **FLUX 3 Image Klein INT8** in a new desktop chat or use the CLI.

```powershell
.\scripts\windows\setup-generators.ps1 -Model flux3-int8
.\build\windows-x64\MiniLLCli.exe --generate flux3-int8 --prompt "A red lighthouse at sunset" --width 1024 --height 1024 --steps 16 --seed 42 --count 4 --output lighthouse.png
```

On Linux use `bash scripts/linux/setup-generators.sh flux3-int8` and the same
CLI options. The same MiniLang transformer converts Q8_0
blocks to one signed INT8 scale per output channel on the first pass.
It quantizes activations per token and uses INT32 accumulators for Q, K, V,
the attention output and both feed-forward projections. Attention and VAE
matrix products use mixed precision. The text encoder retains Q4_K_M weights.
Changing the checkpoint or arithmetic can change details even at the same seed.
Run `scripts/windows/benchmark-flux-int8.ps1` with both variants installed to
reproduce the [RTX 5080 timings](benchmarks/rtx-5080-flux-int8.md).

#### Speech and benchmarks

Use `--read-aloud` for completed replies or `--read-aloud-live` for
sentence-by-sentence speech in interactive chat. Both require a Windows
or Linux GPU build and the Drama 3 weights. The default chat voice is
`--voice 1`. For `--generate drama3` the default is `--voice random`.
Choose `--voice 1`, `--voice 2` or `--voice 3` for the same speaker
references as in the desktop app. These profiles use seed 23 by default.
A seed alone controls sampling and can give different speakers for
different texts.

```powershell
.\build\windows-x64\MiniLLCli.exe --model .\model.gguf --read-aloud-live --voice 2
```

With `--generate drama3`, use `--play` to listen during synthesis.
Without this flag the CLI only writes files. Windows uses the default
WinMM output device. Linux loads SDL2 (`libSDL2-2.0.so.0`, provided by
`libsdl2-2.0-0` on Ubuntu) only when playback is requested. If audio output
is unavailable, MiniLLM reports the error and continues saving the recording.
Repeat `--prompt` to generate several WAV files in one Drama 3 session.
The example writes `voice.wav` and `voice-2.wav`. Each text starts with
the specified seed and its own speech history.

```powershell
.\build\windows-x64\MiniLLCli.exe --generate drama3 --prompt "Guten Morgen!" --prompt "Der Leuchtturm steht am Meer." --output voice.wav --voice 2 --seed 23 --play
```

By default (`--cpu-expert-layers 20`) on GPUs reporting at least 15 GiB,
MiniLLM loads experts on demand across all 40 layers. Two GPU buffers hold
up to 6,656 experts in total. The session also reuses GPU commands and the
fixed system prefix up to the first user token. The live decoder sends
contiguous 44.1 kHz PCM blocks to the device and saves the same samples in
one WAV. The initial buffer adapts to generation speed. Short clips can
fit in one block. Slower GPUs can run out of queued audio.

On smaller GPUs or with other settings, `--cpu-expert-layers` selects how
many initial layers (0–40) stream the eight selected experts from host
memory. Increase the value above 20 to reduce VRAM use. All expert
arithmetic runs on the GPU. Use short passages. Speech stops at
the end token, 960 audio frames (about 44.6 seconds), or 1024 combined
prompt and audio positions, whichever comes first.
If the first 48 frames (about 2.2 seconds) contain only silence, Drama 3
retries with the next seed, up to twice. An explicit seed makes this sequence
repeatable. Avoid starting prompts with a long deliberate pause.

Run `./scripts/windows/benchmark-speech.ps1` with the MiniLang compiler,
CLI and model installed to compare separate processes and shared sessions.
Add `-Stream` to measure the first PCM block without playing sound. This
also checks the streamed samples against the finished WAV, verifies the
standalone output and cancels a request after its first block.
See the [RTX 5080 speech timings and output checks](benchmarks/rtx-5080-speech.md).

To time local generation on Windows, run
`./scripts/windows/benchmark-generators.ps1` after building the CLI and
installing the models. Each run starts a new process and includes loading
and saving. See the [RTX 5080 before/after measurements](benchmarks/rtx-5080-optimized.md)
and [single images versus series](benchmarks/rtx-5080-image-series.md).

The following example uses the imports prepared by the build scripts.
Compile it with the matching GPU define, such as `-DMLLM_MINILANG_VULKAN=1`.

```minilang
import std.llm_generation as generation

function main(args)
  job = generation.Request.create("flux3", "A fox resting in soft snow", "fox.png")
  job.seed = 23
  print job.run()
end function
```

The regular smoke tests cover input validation, PNG and WAV encoding,
and output protection without model weights. After a Windows Vulkan build
and model setup, run `scripts/windows/test-generators.ps1` to exercise the
desktop queue, file creation and history reload with real models. Use
`-Model flux3`, `-Model sd35` or `-Model drama3` to test one model.
Use `-Model drama3 -Play` to also exercise the Windows audio device.
On Linux, set `MLLM_TEST_PLAYBACK=1` when running `scripts/linux/test.sh`
to test queuing and stopping audio. Set `SDL_AUDIODRIVER=dummy` for
a headless playback test with SDL2 installed.
Run `scripts/windows/test-image-series.ps1` to compare the second image of a
series with a standalone request using the same seed on each standard image model.
Use `-Model sd35-int8` or `-Model flux3-int8` with either script for INT8.
`tests/llm_flux_int8.ml` verifies INT8 arithmetic, the SD attention layout
and decoder attention. Pass the Q8_0 GGUF as its first argument to check FLUX attention too.

## Terminal chat

### Windows x64

```powershell
.\scripts\windows\MiniLLCli.ps1
.\scripts\windows\MiniLLCli.ps1 -DemoTools
.\scripts\windows\MiniLLCli.ps1 -SettingsPath .\examples\chat.json
.\scripts\windows\setup.ps1 -DownloadProjector
.\scripts\windows\MiniLLCli.ps1 -ProjectorPath .\build\mmproj-Qwen_Qwen3.5-2B-bf16.gguf
```

The launcher downloads Qwen3.5-2B-Q4_K_M as needed and builds `MiniLLCli.exe`.
Use `-ModelPath` and `-ProjectorPath` to supply your own GGUF files. The CLI
streams text by default and reports the token rate after each response.
`-DemoTools` enables the MiniLang `add_numbers` example. The agent then streams
tool calls and results as well.

| Chat command | Action |
| --- | --- |
| `/reset` | Clear the current history |
| `/exit` | Quit |
| `/image FILE \| QUESTION` | Send an image and a question |
| `/audio FILE \| QUESTION` | Send audio and a question |
| `/save FILE` and `/load FILE` | Save and load chat history |
| `/stats` | Show the last response's statistics |
| `/devices` | List devices and driver availability |
| `/device cpu`, `/device auto`, `/device vulkan:0` | Switch device in the running chat |
| `/system TEXT` | Set the system prompt for the next answer |
| `/reasoning auto\|off\|on` | Set the Qwen3.5 reasoning mode |

### Linux x64

```bash
MINILANG_HOME=/path/to/MiniLangCompilerML MINILLM_NVRTC_LIB=/path/to/cuda-12/lib64 bash scripts/linux/build.sh
build/linux-x64/MiniLLCli \
  --model build/Qwen_Qwen3.5-2B-Q4_K_M.gguf --cpu
```

Linux GPU builds support Vulkan, CUDA, and OpenCL. Media input uses GdkPixbuf
and libsndfile (`libgdk-pixbuf-2.0-0` and `libsndfile1` on Debian and Ubuntu).
With `--projector` and `/image` or `/audio`, the CLI uses the same GGUF projectors
as on Windows.

Available options include `--settings`, `--model`, `--projector`,
`--chat-profile`, `--context-overflow`, `--context`, `--batch`, `--threads`,
`--backend`, `--device`, `--gpu-layers`, `--cpu`, `--max-tokens`, `--timeout-ms`, `--stop`
(repeatable), `--max-summary-chars`, `--temperature`, `--top-k`, `--top-p`,
`--seed`, `--repeat-penalty`, `--max-tool-calls`, `--system`, and `--reasoning`.
CLI values override values in the settings file. Relative model paths in a
settings file resolve against the current working directory.

## OpenAI-compatible server

The desktop and CLI provide `GET /v1/models`, `GET /v1/models/{id}`, and
`POST /v1/chat/completions`. The chat endpoint accepts text conversations,
including initial system or developer instructions, and supports streaming
with `stream: true`. Use `stream_options: {"include_usage": true}` for token
counts in the stream. Requests can set `max_completion_tokens` (or
`max_tokens`), `temperature`, `top_p`, `seed`, and `stop`.

The desktop lists saved local profiles with available GGUF files. Use the
profile ID from `GET /v1/models`. It includes the profile name in the `name`
field. MiniLLM reuses the loaded model when its settings
match and switches models on demand. Desktop and API requests share the same
inference runtime and run one at a time. API conversations use the messages
sent by the client. The API's scope is local text chat.

Start the CLI server with one or more GGUF files. Each `--model-id` names the
preceding `--model`. By default the CLI uses the filename without `.gguf`.
The CLI loads all configured models at startup.

```powershell
.\build\windows-x64\MiniLLCli.exe --serve --model C:\models\chat.gguf --model-id local-chat
```

```bash
build/linux-x64/MiniLLCli --serve --cpu --model /models/chat.gguf --model-id local-chat
```

Both apps default to `http://127.0.0.1:8080/v1`. Set `MINILLM_API_KEY` in the
environment before starting MiniLLM to require a Bearer token. The CLI
requires a key if you use `--host` to bind outside loopback. The server uses
HTTP. For HTTPS access, put it behind a TLS reverse proxy.

```python
import os
from openai import OpenAI

client = OpenAI(
    base_url="http://127.0.0.1:8080/v1",
    api_key=os.environ.get("MINILLM_API_KEY") or "local",
)
model = client.models.list().data[0].id
reply = client.chat.completions.create(
    model=model,
    messages=[{"role": "user", "content": "Erkläre mir den Begriff GGUF."}],
    max_completion_tokens=256,
)
print(reply.choices[0].message.content)
```

Run `python tests/llm_server_smoke.py` against a running instance with a local
text model to check model discovery, completions, and streaming.

## MiniLang API

`llm.devices()` returns the usable device IDs, labels and memory sizes.
`Model.execution()` reports the effective backend, device and fallback reason.
Call `Model.selectDevice(backend, deviceId)` after closing that model's
sessions, or use `Chat.selectDevice` between turns to retain history and
tools. An unchanged selection reuses the loaded model. A failed transactional
switch leaves the previous model available. Opening the replacement before
releasing the previous model can require additional RAM or VRAM.
Keep each model and its sessions on one owner, and serialize device changes
with generation when coordinating them from worker threads.

For an embedded MiniLang application, use the generated import tree
(`build/imports` on Windows, `build/linux-imports` on Linux) after building
MiniLLM. Define `MLLM_MINILANG_VULKAN`, `MLLM_MINILANG_CUDA`, and
`MLLM_MINILANG_OPENCL` when compiling your application. Ship the driver
bridge and the `model-plugins` directory beside your executable. On Windows,
define `MLLM_CPU_AVX2` and ship `MiniLLMCpu.dll` to enable the packed CPU
path when it is present in your build.
Use the same MiniLang compiler version and garbage-collection mode as the
plugins. The Windows build uses `--gc-concurrent`. Ship the platform's
`minillm_plugin_abi` library alongside the corresponding executable.

```minilang
import std.llm as llm
import std.llm_chat as chat
import std.llm_settings as cfg

function main(args)
  for each device in llm.devices()
    print device.id + " " + device.displayName()
  end for
  conversation = chat.Chat.open(cfg.Settings.defaults(args[0]))
  selected = conversation.selectDevice("cpu", "")
  print selected.deviceName
  // Pass an ID returned by llm.devices(), for example "cuda:0".
  if len(args) > 1 then
    selected = conversation.selectDevice("auto", args[1])
    print selected.deviceName
  end if
  conversation.close()
end function
```

```minilang
import std.llm_chat as chat
import std.llm_settings as cfg

function addNumbers(call)
  return str(call.getNumber("a") + call.getNumber("b"))
end function

function allowCall(call)
  return true
end function

function main(args)
  settings = cfg.Settings.defaults(args[0])
  settings.maxTokens = 160
  conversation = chat.Chat.open(settings)
  tool = chat.Tool.createWithApproval("add_numbers", "Add two numbers.", [
    chat.TypedParameter("a", "First number", true, "number"),
    chat.TypedParameter("b", "Second number", true, "number")
  ], addNumbers, allowCall)
  conversation.addTool(tool)
  agent = chat.Agent.create(conversation)
  answer = agent.run("Use add_numbers to add 17.5 and 23.25.")
  print answer.text
  conversation.close()
end function
```

`Chat.send(text)` returns `Response(text, toolCalls, raw, stats)`. To handle
tool calls yourself, submit results with `Chat.addToolResult(call, result)`
and resume with `Chat.continueChat()`. `Agent.run(text)` executes registered
MiniLang handlers, and `Agent.runMedia(text, paths)` accepts an image or audio
file. Supply a single path or an array of paths. Set `settings.projectorPath`
to load a compatible projector before creating the session.

For streaming chat, call `Chat.beginStream(text)` or
`beginMediaStream(text, paths)`, then call `nextPiece()` until it returns
`void`. `streamResponse()` returns the complete response, including tool calls.
`cancelStream()` discards the incomplete chat message. For streaming agents,
call `Agent.beginStream(text)` or `beginMediaStream(text, paths)`, followed by
`nextEvent()`. Events are `text`, `tool_call`, `tool_result`, and `done`. The
handler runs on the `nextEvent()` call after `tool_call`. You can cancel with
`Agent.cancelStream()` before that call. Rejected and cancelled turns restore
the previous conversation and summary. Tool handlers that already ran retain
their external effects, including written files.

`Chat.save(path)` atomically writes a completed chat to JSON.
`Chat.load(settings, path)` restores it. Use `Chat.restore(path)` to load
history into an existing chat with a loaded model. Register tools again
after restoring a chat. `Chat.reset()` clears the history and its summary.
`Chat.close()` releases the session and model. A saved chat requires a
matching model path and chat profile. Keep any referenced images or audio at
their original paths.

The low-level `std.llm` API provides `Model.open`, `attachProjector`,
`supportsVision`, `supportsAudio`, `newSessionWithOptions`,
`Session.generateWithOptions`, `beginWithOptions`, `nextPiece`, `cancel`,
`lastReusedTokens`, `configure(timeoutMs, stopSequences)`, `stats()`, and
`close`. Statistics include prompt, output, and reused token counts, elapsed
time, time to first token, and the finish reason. Close sessions before
closing their model. The deadline covers tokenization, media preprocessing,
prefill, and generation. A GPU operation already in flight can finish before
an interruption takes effect.

## Settings and tuning

`Settings.defaults(modelPath)`, `Settings.fromJson(text)`,
`Settings.fromXml(text)`, and `Settings.load(path)` use the same settings
schema. See [chat.json](examples/chat.json) and [chat.xml](examples/chat.xml)
for examples. XML uses a flat `<llm>` document, with multiple `stopSequences`
separated by `|`. JSON uses a string array for stop sequences and supports
literal UTF-8 text, numbers, and booleans. The parser rejects `\uXXXX` escapes,
unknown keys, and out-of-range values.

| Setting | Default | Effect |
| --- | --- | --- |
| `backend` | `auto` | Select `cpu`, `vulkan`, `cuda`, or `opencl` |
| `device` | `""` | Select a concrete device ID from `MiniLLCli --devices` |
| `requireGpu` | `false` | Require a GPU when `backend=auto` |
| `gpuLayers` | `-1` | Offload all supported layers, or set `0` for CPU |
| `contextTokens` | `4096` | Maximum context length |
| `batchTokens` | `512` | Upper bound on the token batch size for CPU text prompts |
| `threads` | `0` | CPU projection workers. `0` selects automatically and `1` uses the calling thread |
| `maxTokens` | `0` | Optional response length limit. Set a positive token count to cap replies. With zero, local generation can use the remaining context and remote generation uses the provider's limit. |
| `timeoutMs` | `0` | Time limit per generation. `0` disables it |
| `stopSequences` | `[]` | Up to 16 sequences that stop generation and are omitted from the output |
| `temperature` | `0` | `0` selects greedy decoding |
| `topK` / `topP` | `40` / `0.95` | Sampling limits |
| `seed` | `0` | Sampling seed |
| `repeatPenalty` | `1.0` | Repetition penalty |
| `stopOnRepetition` | `true` | Stop local chat generation when a long, exact token loop repeats. Turn this off for prompts that intentionally request repeated text. |
| `maxToolCalls` | `4` | Tool calls per agent run |
| `maxToolArgumentChars` | `4096` | Limit per tool argument |
| `maxToolResultChars` | `8192` | Limit per tool result |
| `contextOverflow` | `drop_oldest` | Drop the oldest complete turns. Other options are `summarize` and `error` |
| `maxSummaryChars` | `2000` | Maximum length of the automatic summary |
| `chatProfile` | `auto` | Can also be set to `qwen3`, `qwen35`, `qwen25`, `chatml`, `llama3`, `qwen3asr`, `harmony`, or `mistral` |
| `systemPrompt` | `You are a helpful assistant.` | Instructions for the next prompt, up to 16,000 characters |
| `reasoningMode` | `auto` | Qwen3, Qwen3.5, and Qwen3.8 accept `off` and `on`. gpt-oss accepts `low`, `medium`, and `high`. |
| `projectorPath` | `""` | Load a compatible `mmproj` for image or audio input |

The [Qwen3.5-2B model card](https://huggingface.co/Qwen/Qwen3.5-2B) documents
a thinking switch. MiniLLM exposes that switch as `off` and `on`. The token rate
measures decoding after the first token by excluding the time to first token.
For single-token output, it uses the full response time.

For text-only turns, MiniLLM reuses matching prefixes in the KV cache. On the
GPU, Qwen3.5 also keeps up to four checkpoints for its recurrent state.
Multimodal history is evaluated in full. The context policy applies when the
new prompt exceeds the available context. CPU prefill reuses decoded quantized
rows across multiple tokens. Its batch size is also capped at
`131072 / embedding_length` to limit activation memory. `threads` also
controls CPU projections during partial GPU offload. Windows builds use the
concurrent MiniLang garbage collector (`--gc-concurrent --gc-limit 256m`).
CLI and GUI builds reserve 24 GiB of virtual heap for large GGUF files.

Tool parameters support `string`, `number`, `integer`, `boolean`, `object`, and
`array`. The runtime validates names, types, required parameters, duplicates,
and size limits before invoking a handler. Results must be free of structural
markers. The tool-call parsers support `qwen3`, `qwen35`, `qwen25`, `llama3`,
`chatml`, `harmony`, and `mistral`. Tool-call generation depends on the model
and prompt.

## Models and tests

The Windows GPU test downloads Qwen3.5-2B-Q4_K_M from
[bartowski's repository](https://huggingface.co/bartowski/Qwen_Qwen3.5-2B-GGUF/blob/main/Qwen_Qwen3.5-2B-Q4_K_M.gguf).
It pins revision `7d26695454df6de5fbcce2e58681e62dae06ce43` and SHA-256
`57a1085840f497d764a7fc5d346922dbde961efb54cc792ea81d694fd846a1d8`.

```powershell
.\scripts\windows\test.ps1
.\scripts\windows\test.ps1 -WithMedia
.\scripts\windows\test.ps1 -WithQwen3
.\scripts\windows\test.ps1 -Backend OpenCL -WithMedia
.\scripts\windows\test.ps1 -Backend CUDA -NvrtcBin 'C:\path\to\CUDA-12\bin'
```

The baseline test covers GPU placement, agent streaming, tool calls, saving and
loading chats, summarization, stop sequences, timeouts, statistics, system
prompts, Qwen3.5 reasoning, JSON and XML settings, KV-cache reuse, and context
trimming. `-WithMedia` also downloads the
[Qwen3.5 image projector](https://huggingface.co/bartowski/Qwen_Qwen3.5-2B-GGUF/blob/main/mmproj-Qwen_Qwen3.5-2B-bf16.gguf)
and [Qwen3-ASR-0.6B with its audio projector](https://huggingface.co/ggml-org/Qwen3-ASR-0.6B-GGUF).
The tests create an image of a red square and a short speech sample. The
downloads and test files go in the Git-ignored `build/` directory.
`-WithQwen3` also tests [Qwen3-0.6B in Q5_0](https://huggingface.co/second-state/Qwen3-0.6B-GGUF/blob/main/Qwen3-0.6B-Q5_0.gguf).

```bash
bash scripts/linux/test.sh
MLLM_BACKEND=vulkan bash scripts/linux/test.sh
MLLM_BACKEND=vulkan MLLM_VULKAN_ALLOW_SOFTWARE=1 bash scripts/linux/test.sh
```

The Linux GPU tests accept six optional paths. Pass the vision model, image
projector, image, ASR model, audio projector, and audio file in that order. Set
`MLLM_TEST_MODEL` to a Qwen3.5 GGUF path to run the decoder test.
`MLLM_VULKAN_ALLOW_SOFTWARE=1` allows a software Vulkan driver for testing.
Passing a real model to
`build/linux-x64/llm_cpu_batch_smoke build/Qwen3-0.6B-Q5_0.gguf` also exercises
GGUF inference with four CPU workers.

The engine supports Llama 3 with GPT-2 BPE, Qwen3, Qwen3.5, Qwen3.8, Qwen3-ASR,
OpenAI gpt-oss with MXFP4 experts, and the Mistral 3 text decoder with Tekken
BPE used by Devstral Small 2.

The model catalog includes Qwen3.8 27B in IQ3_XXS and Q3_K_M, Qwen3 14B in
Q6_K, and Devstral Small 2 24B in Q4_K_M. Devstral uses the Mistral chat
format and can call registered MiniLang tools. Projector support for these
Mistral models is currently unavailable.

In MiniLLMGui, select **OpenAI gpt-oss-20b · MXFP4** in the Hugging Face model
catalog and save it as a local model profile. Use the
[MXFP4 GGUF](https://huggingface.co/ggml-org/gpt-oss-20b-GGUF/blob/main/gpt-oss-20b-MXFP4.gguf)
with a 4,096-token starting context and full GPU offload on a 16 GB GPU.
Use the CPU backend if the model and context do not fit in VRAM. gpt-oss
processes text and supports MiniLang tools through Harmony. The chat stream
displays the final answer.

The GGUF loader reads Float32, Float16, BFloat16, Q4_0, Q4_1, Q5_0, Q5_1, Q8_0,
Q3_K, Q4_K, Q5_K, Q6_K, IQ3_XXS, IQ4_XS, and MXFP4. Image input requires a
compatible Qwen3.5 projector,
and transcription requires a compatible Qwen3-ASR projector. Both paths are
available in GPU builds for Windows and Linux. The image encoder resizes
images to a maximum of 192 pixels on the longest edge. The audio decoder
uses available system codecs and processes up to 30 seconds per file.

Vulkan uploads quantized matrices through staging buffers into local GPU
memory. Fully offloaded Qwen3.5, Qwen3, Qwen3-ASR, and Llama decoders use a
GPU graph when their context buffers fit in device memory. Prompt batches,
attention, and intermediate decoder values stay on the GPU. The CLI reports
the execution path at startup. The library exposes it through
`Session.executionBackend()`. Budget additional memory for the KV cache,
scratch buffers, and projector. Use one active caller per session handle.

On Vulkan devices with coherent system memory, partial placement uses the same
decoder graph with weights in both VRAM and system RAM (`vulkan-split-graph`).
`gpuLayers` controls the number of layers kept in VRAM. The graph streams large
system-memory weight blocks through a reusable device buffer of up to 128 MiB.
This lets projection shaders read those weights locally while keeping peak
VRAM bounded. Vulkan uses direct system-memory reads when the buffer is
unavailable or `MLLM_VULKAN_DIRECT_HOST_WEIGHTS=1` is set. Devices that cannot
allocate compatible system buffers retain the CPU/GPU execution path.

### Adding model loaders

## Model plugins

The Windows and Linux builds compile the sources in `model-plugins/` into
native libraries. MiniLLM loads them from `model-plugins/` beside the
executable. The Windows setup, Linux `.deb`, and portable packages include
the libraries. Run `MiniLLCli --list-models` (or `minillm --list-models`
from the `.deb`) to show the architectures, download URLs, and any plugin
loading errors.

The same registry serves the GUI catalog, GGUF preview, and inference.
Model plugins specify the architecture and any GGUF variant checks, decoder
and projector hooks, and reference downloads. Image and speech plugins supply
their generation or transcription hooks and asset lists. Models selected
from disk are matched against their GGUF metadata. Saved chats continue to
resolve their model profiles and local model files.

### Add a download to an installed model plugin

Set `MINILLM_MODEL_PLUGIN_DIR` to an absolute directory you control. Add a
file ending in `.models.json` there and restart MiniLLM. The catalog can add
downloads for an installed plugin ID. Use the repository's commit revision
to pin the file. Add `projector` when the selected GGUF needs a matching
projector file from the same revision.

```json
{
  "version": 1,
  "plugin": "lfm2",
  "models": [
    {
      "title": "LFM2 350M · Q8_0",
      "repo": "LiquidAI/LFM2-350M-GGUF",
      "filename": "LFM2-350M-Q8_0.gguf",
      "revision": "8fdc9d526b7ed346b19257551b05816c7912ecc2"
    }
  ]
}
```

### Add a native model plugin

Use an existing plugin such as [LFM2](model-plugins/lfm2.ml) or
[Qwen3.5](model-plugins/qwen35.ml) as a starting point. The library uses one
entry package and marks its parameterless `createPlugin()` with
`@[MiniLLM.ModelPlugin(1, "...")]`. The factory returns a descriptor function.
MiniLLM passes that function the API lookup from
[`std/llm_model_plugin_services.ml`](std/llm_model_plugin_services.ml). Use
that API to share decoding and GPU services with the host. A plugin can also
supply its own decoder and variant check. See the [LFM2 implementation](std/llm_lfm2_cpu.ml)
for the model and CPU session interface, including `newSession(context)`.

Compile the library with the same MiniLang toolchain as the application,
using `--target windows-x64 --emit library --gc-concurrent` for `.dll` or
`--target linux-x64 --emit library` for `.so`. Name the image
`minillm-model-<id>.dll` or `minillm-model-<id>.so`, place it in
`MINILLM_MODEL_PLUGIN_DIR`, and restart MiniLLM. Install native plugins from
sources you trust. They execute with MiniLLM's process permissions.

## Packages

Download the Windows x64 setup or Linux amd64 package from
[GitHub Releases](https://github.com/MiniLangProject/MiniLLM/releases).
Each release includes a `SHA256SUMS.txt` file for checking downloads.
Model weights and projectors are obtained separately.

On Windows, run `MiniLLM-<version>-win-x64-setup.exe`. The installer adds
the GUI to the Start menu and installs `MiniLLCli.exe` alongside it in
`%LOCALAPPDATA%\Programs\MiniLLM`. It runs without administrator rights.
Uninstall it from Windows Settings. App data under `%APPDATA%\MiniLLM`
and downloaded model files are kept. This build uses Vulkan for GPU chat
and also offers CPU mode. Local image and speech generation requires OpenCL.

On Ubuntu 24.04 or another amd64 Debian-based distribution with glibc 2.39
or newer, install the `.deb` and launch the CPU CLI.

```bash
sudo apt install ./minillm_1.0.0_amd64.deb
minillm --help
minillm --model /path/to/model.gguf --cpu
```

### Build packages

Set the MiniLang compiler location as described above. To build the Windows
setup, install Inno Setup 6. The versioned setup uses the version from `VERSION`.

```powershell
.\scripts\windows\build.ps1 -Backend Vulkan
.\scripts\windows\build-installer.ps1
```

To build the Linux `.deb`, use an amd64 Linux environment with `dpkg-deb`
and `readelf`.

```bash
MLLM_BACKEND=cpu bash scripts/linux/build.sh
bash scripts/linux/package-deb.sh
```

The existing portable package commands use binaries built with the selected
backend.

```powershell
.\scripts\windows\package.ps1
```

```bash
bash scripts/linux/package.sh                 # CPU build
MLLM_BACKEND=vulkan bash scripts/linux/package.sh  # Vulkan build
MLLM_BACKEND=cuda bash scripts/linux/package.sh    # CUDA build
MLLM_BACKEND=opencl bash scripts/linux/package.sh  # OpenCL build
```

Packages under `build/packages/` contain the programs and the MiniLLM license.

The chat projector handles image input and audio transcription from files.
The MiniLang generators create images and speech from text.
KV-cache prefix reuse applies to text-only turns. For models outside the
automatically detected templates, select a compatible chat profile and use
a model architecture supported by the engine.
