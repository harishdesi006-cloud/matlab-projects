# MATLAB & Simulink Projects

Curated collection of MATLAB scripts and Simulink / Simscape Electrical models — deduplicated, wired, tested from a clean workspace (no hardcoded paths or missing variables), and paired with rendered block diagrams **and** simulated scope waveforms.

## Portability Guarantee
Every `.slx` model that depends on workspace variables or `.mat` files uses model-relative `PreLoadFcn` / `InitFcn` callbacks (`fileparts(get_param(bdroot,'FileName'))`), so you can clone this repo onto **any laptop** and hit **Run** from any MATLAB working directory without "undefined variable" errors.

---

## Projects

### 1. [`dab-converter/`](dab-converter/)
Fully wired **Dual Active Bridge (DAB) DC-DC converter** (`400 V → 300 V`, `fsw = 10 kHz`) using Simscape Electrical Foundation / `ee_lib` blocks for MATLAB R2025b.
- `build_DAB_converter_v3.m` — programmatic model builder (populates `generatePWM` before wiring, sets `Vth = 0.5 V`, adds `double` conversions after `NOT` gates, adds `Memory` block to break the algebraic loop, and wires all physical & control ports).
- `DAB_converter.slx` — ready-to-run fully wired Simulink model.

*(Tip: increase `Cout` to `470–1000 µF` and reduce proportional gain `P` to reduce steady-state output voltage ripple.)*

| Block Diagram | Simulated Scope Output |
|---|---|
| ![DAB Converter Diagram](dab-converter/diagrams/DAB_converter.png) | ![DAB Converter Scope](dab-converter/results/DAB_converter_scope.png) |

---

### 2. [`dc-bus-ai-controller/`](dc-bus-ai-controller/)
DC-bus voltage regulation comparing classical PI control against AI/ML replacements (feed-forward neural network, regression tree, and bagged-tree ensemble).
- `build_boost_converter_PI_reference.m` & `Boost_Converter_PI_Reference.slx` — averaged boost-converter PI reference model (settles at `300.00 V`).
- `ai_pi.slx`, `trainedModel.mat`, & `duty_ens.mat` — buck/DC-bus converter model with regression-based controller (portable `PreLoadFcn`/`InitFcn` loads `trainedModel.mat` relative to the `.slx`).
- `TreeModelFromRegressionLearner.slx` & `TreeModelFromRegressionLearnerData.mat` — Regression Learner tree model and data.
- `train_ai_controller.m`, `fix_ai_pi.m`, `package_for_submission.m`, & `Case Study DCbusData.csv (1).xlsx` — training/helper scripts (relative dataset paths) and training dataset.

#### AI/PI Buck Converter (`ai_pi.slx`)
| Block Diagram | Simulated Scope Output |
|---|---|
| ![AI PI Diagram](dc-bus-ai-controller/diagrams/ai_pi.png) | ![AI PI Scope](dc-bus-ai-controller/results/ai_pi_scope.png) |

#### Boost Converter PI Reference (`Boost_Converter_PI_Reference.slx`)
| Block Diagram | Simulated Scope Output |
|---|---|
| ![Boost PI Diagram](dc-bus-ai-controller/diagrams/Boost_Converter_PI_Reference.png) | ![Boost PI Scope](dc-bus-ai-controller/results/Boost_Converter_PI_Reference_scope.png) |

#### Regression Tree Model (`TreeModelFromRegressionLearner.slx`)
| Block Diagram | Simulated Scope Output |
|---|---|
| ![Tree Model Diagram](dc-bus-ai-controller/diagrams/TreeModelFromRegressionLearner.png) | ![Tree Model Scope](dc-bus-ai-controller/results/TreeModelFromRegressionLearner_scope.png) |

---

### 3. [`watertank-control/`](watertank-control/)
Water-tank level control comparing **LQG**, **LSTM**, and **TD3 RL-PID** controllers.
- `watertank_comparison_final.slx` — combined comparison model (hardcoded Windows paths replaced with portable model-relative callbacks).
- `watertank_lstm_control.slx` — standalone LSTM controller (`PreLoadFcn`/`InitFcn` auto-loads `lstmModel.mat` and sets `Ts`, `Tf`, `Href`, `h0`).
- `watertankLQG.slx` — standalone LQG controller (added missing `PreLoadFcn`/`InitFcn` so `Tf` and `lstmModel.mat` load automatically).
- `rlwatertankPIDTune.slx` — RL-based PID tuning (added missing `PreLoadFcn`/`InitFcn` so `agent` loads automatically from `WaterTankPIDtd3.mat`).
- `lstmModel.mat`, `WaterTankPIDtd3.mat`, `project_variables.mat`, `project_variablelstm.mat`, & `myBasisFcn.m`.
- `controller_comparison_plot.png` & `controller_comparison_result.png` — original comparison plots.

#### Combined Comparison (`watertank_comparison_final.slx`)
| Block Diagram | Simulated Scope Output |
|---|---|
| ![Water Tank Comparison Diagram](watertank-control/diagrams/watertank_comparison_final.png) | ![Water Tank Comparison Scope](watertank-control/results/watertank_comparison_final_scope.png) |

#### LSTM Control (`watertank_lstm_control.slx`)
| Block Diagram | Simulated Scope Output |
|---|---|
| ![Water Tank LSTM Diagram](watertank-control/diagrams/watertank_lstm_control.png) | ![Water Tank LSTM Scope](watertank-control/results/watertank_lstm_control_scope.png) |

#### LQG Control (`watertankLQG.slx`)
| Block Diagram | Simulated Scope Output |
|---|---|
| ![Water Tank LQG Diagram](watertank-control/diagrams/watertankLQG.png) | ![Water Tank LQG Scope](watertank-control/results/watertankLQG_scope.png) |

#### RL PID Tuning (`rlwatertankPIDTune.slx`)
| Block Diagram | Simulated Scope Output |
|---|---|
| ![RL Water Tank PID Diagram](watertank-control/diagrams/rlwatertankPIDTune.png) | ![RL Water Tank PID Scope](watertank-control/results/rlwatertankPIDTune_scope.png) |

---

### 4. [`power-electronics/`](power-electronics/)
- `poelec.slx` — Simscape Electrical switching circuit with MOSFET, diode, LC filter, stepped load, filters, and PI voltage control (regulates at `12 V` across load changes).

| Block Diagram | Simulated Scope Output |
|---|---|
| ![Power Electronics Diagram](power-electronics/diagrams/poelec.png) | ![Power Electronics Scope](power-electronics/results/poelec_scope.png) |
