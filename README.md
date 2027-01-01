# MATLAB & Simulink Projects

Curated collection of MATLAB scripts and Simulink / Simscape Electrical models, deduplicated to keep the latest working version of each project, with all required data/model files and rendered diagram previews included so anyone can inspect and run them right away.

## Projects

### 1. [`dab-converter/`](dab-converter/)
Programmatic builder for a **Dual Active Bridge (DAB) DC-DC converter** using Simscape Electrical Foundation Library (`fl_lib` / `ee_lib`) blocks confirmed for MATLAB R2025b.
- `build_DAB_converter_v3.m` — latest builder script (fixed so `generatePWM` populates its 2-input / 2-output script before signal wiring).
- `DAB_converter.slx` — generated Simulink model (control side wired; physical electrical pins ready for final connection per script output).

![DAB Converter Model](dab-converter/diagrams/DAB_converter.png)

---

### 2. [`dc-bus-ai-controller/`](dc-bus-ai-controller/)
DC-bus voltage regulation comparing classical PI control against AI/ML replacements (feed-forward neural network, regression tree, and bagged-tree ensemble).
- `build_boost_converter_PI_reference.m` & `Boost_Converter_PI_Reference.slx` — averaged boost-converter PI reference model.
- `train_ai_controller.m` — trains a feed-forward neural network to emulate the PI controller (reads `Case Study DCbusData.csv (1).xlsx` via relative path and computes delta error automatically if missing).
- `TreeModelFromRegressionLearner.slx` & `TreeModelFromRegressionLearnerData.mat` — Regression Learner tree model and data.
- `ai_pi.slx`, `trainedModel.mat`, & `duty_ens.mat` — buck/DC-bus converter model with regression-based controller and trained models.
- `fix_ai_pi.m` — latest revision (bagged-tree ensemble training, anti-windup trim integrator, auto-tuning; uses relative dataset path).
- `package_for_submission.m` — helper script to bundle the model, MAT file, plots, and README (uses relative dataset path).
- `Case Study DCbusData.csv (1).xlsx` — DC-bus training dataset (`Vdc reference`, `Vdc Sensed`, `PI Input`, `PI Output`).

**AI/PI Buck Converter (`ai_pi.slx`)**
![AI PI Buck Converter](dc-bus-ai-controller/diagrams/ai_pi.png)

**Boost Converter PI Reference (`Boost_Converter_PI_Reference.slx`)**
![Boost Converter PI Reference](dc-bus-ai-controller/diagrams/Boost_Converter_PI_Reference.png)

**Regression Tree Model (`TreeModelFromRegressionLearner.slx`)**
![Tree Model From Regression Learner](dc-bus-ai-controller/diagrams/TreeModelFromRegressionLearner.png)

---

### 3. [`watertank-control/`](watertank-control/)
Water-tank level control comparing **LQG**, **LSTM**, and **TD3 RL-PID** controllers.
- `watertank_comparison_final.slx` — combined comparison model.
- `watertank_lstm_control.slx` — standalone LSTM controller model.
- `watertankLQG.slx` — standalone LQG controller model.
- `rlwatertankPIDTune.slx` — RL-based PID tuning model.
- `myBasisFcn.m` — basis function helper.
- `lstmModel.mat` & `WaterTankPIDtd3.mat` — trained model files loaded by the Simulink models.
- `project_variables.mat` & `project_variablelstm.mat` — saved workspace variables (`Href`, `Tf`, `Ts`, `h0`, `agent`, `lstmModel`, simulation outputs).
- `controller_comparison_plot.png` & `controller_comparison_result.png` — result comparison plots.

**Combined Comparison (`watertank_comparison_final.slx`)**
![Water Tank Comparison Final](watertank-control/diagrams/watertank_comparison_final.png)

**LSTM Control (`watertank_lstm_control.slx`)**
![Water Tank LSTM Control](watertank-control/diagrams/watertank_lstm_control.png)

**LQG Control (`watertankLQG.slx`)**
![Water Tank LQG](watertank-control/diagrams/watertankLQG.png)

**RL PID Tuning (`rlwatertankPIDTune.slx`)**
![RL Water Tank PID Tune](watertank-control/diagrams/rlwatertankPIDTune.png)

**Controller Comparison Results**
![Controller Comparison Plot](watertank-control/controller_comparison_plot.png)

---

### 4. [`power-electronics/`](power-electronics/)
- `poelec.slx` — Simscape Electrical switching circuit model with MOSFET, diode, filters, and PID control.

![Power Electronics Model](power-electronics/diagrams/poelec.png)
