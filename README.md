# MATLAB & Simulink Projects

Curated collection of MATLAB scripts and Simulink / Simscape Electrical models, deduplicated to keep the latest working version of each project (caches, autosaves, and earlier drafts excluded).

## Projects

### 1. `dab-converter/`
Programmatic builder for a **Dual Active Bridge (DAB) DC-DC converter** using Simscape Electrical Foundation Library (`fl_lib` / `ee_lib`) blocks confirmed for MATLAB R2025b.
- `build_DAB_converter_v3.m` — latest version (supersedes earlier `powerlib`-based drafts).

### 2. `dc-bus-ai-controller/`
DC-bus voltage regulation comparing classical PI control against AI/ML replacements (feed-forward neural network and regression tree / bagged-tree ensemble).
- `build_boost_converter_PI_reference.m` — builds the averaged boost-converter PI reference model.
- `Boost_Converter_PI_Reference.slx` — generated Simulink reference model.
- `train_ai_controller.m` — trains a feed-forward neural network to emulate the PI controller.
- `TreeModelFromRegressionLearner.slx` & `TreeModelFromRegressionLearnerData.mat` — Regression Learner tree model and its data file.
- `fix_ai_pi.m` — latest revision (bagged-tree ensemble training, anti-windup trim integrator, auto-tuning).
- `duty_ens.mat` — trained bagged-tree regression ensemble for `fix_ai_pi.m`.
- `package_for_submission.m` — helper script to bundle `ai_pi.slx`, `duty_ens.mat`, plots, and README.

*Notes:* `fix_ai_pi.m` and `package_for_submission.m` reference an external dataset path (`Case Study DCbusData.csv (1).xlsx`) and `ai_pi.slx` that are not included in this repository.

### 3. `ev-simulation/`
Electric vehicle longitudinal / drive-cycle simulation in Simulink.
- `ev_simulation.slx` — EV Simulink model.
- `ev_simualtion.m` — vehicle, battery, motor, and transmission parameter definitions (note: contains placeholder `C:\path\to\folder` lines and a stray `ss` at the end of the original script).
- `EV_Drive_Cycle_Input.xlsx` — drive cycle input table.

### 4. `watertank-control/`
Water-tank level control comparing LQG, LSTM, and TD3 RL-PID controllers.
- `watertank_comparison_final.slx` — latest combined comparison model (LQG, LSTM, and TD3 RL-PID).
- `watertank_lstm_control.slx` — standalone LSTM controller model.
- `watertankLQG.slx` — standalone LQG controller model.
- `rlwatertankPIDTune.slx` — RL-based PID tuning model.
- `myBasisFcn.m` — basis function helper.
- `project_variables.mat` & `project_variablelstm.mat` — saved workspace variables.
- `controller_comparison_plot.png` & `controller_comparison_result.png` — result plots.

*Note:* Some Simulink models reference external trained MAT files (`lstmModel.mat`, `WaterTankPIDtd3.mat`) that should be placed on the MATLAB path before running.

### 5. `power-electronics/`
- `poelec.slx` — Simscape Electrical switching circuit model with MOSFET, diode, filters, and PID control.
