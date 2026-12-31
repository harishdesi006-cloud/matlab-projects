%% build_DAB_converter_v3.m
% Builds a Dual Active Bridge (DAB) DC-DC converter model using the
% Simscape Electrical Foundation Library / ee_lib blocks confirmed to
% exist in this specific R2025b installation (Specialized Power Systems
% / powerlib is NOT available -- confirmed removed in this release).
%
% Confirmed block paths (from get_param(...,'ReferenceBlock') on this PC):
%   Solver Configuration    -> nesl_utility/Solver Configuration
%   Electrical Reference    -> fl_lib/Electrical/Electrical Elements/Electrical Reference
%   DC Voltage Source       -> fl_lib/Electrical/Electrical Sources/DC Voltage Source
%   MOSFET (Ideal,Switching)-> ee_lib/Semiconductors & Converters/MOSFET (Ideal, Switching)
%   Resistor                -> fl_lib/Electrical/Electrical Elements/Resistor
%   Inductor                -> ee_lib/Passive/Inductor
%   Capacitor               -> fl_lib/Electrical/Electrical Elements/Capacitor
%   Ideal Transformer       -> fl_lib/Electrical/Electrical Elements/Ideal Transformer
%   Voltage Sensor          -> fl_lib/Electrical/Electrical Sensors/Voltage Sensor
%   PS-Simulink Converter   -> nesl_utility/PS-Simulink Converter
%   Simulink-PS Converter   -> nesl_utility/Simulink-PS Converter
%
% WHAT THIS SCRIPT DOES:
%   - Places every block (2 Solver Configs are not needed, 1 per model)
%   - Wires the full CONTROL/SIGNAL side: PI loop, generatePWM (MATLAB
%     Function, phase-shift logic), NOT gates, Goto/From routing, and
%     the Simulink-side input of each Simulink-PS Converter.
% WHAT IT LEAVES FOR YOU (manual, physical/electrical ports only):
%   - DC source -> Q1-Q4 bridge -> Lleak -> Transformer -> Q5-Q8 bridge
%     -> Cout -> Rload -> Voltage Sensor, plus each Simulink-PS Converter
%     physical output -> its MOSFET Gate pin, plus Electrical Reference
%     grounds. These are the small triangular ports in your screenshot --
%     drag-connect them exactly as laid out in your original diagram.

clear; clc;

modelName = 'DAB_converter';
if bdIsLoaded(modelName)
    close_system(modelName, 0);
end
if exist([modelName '.slx'], 'file')
    delete([modelName '.slx']);
end
new_system(modelName);
open_system(modelName);

%% ---- Confirmed block paths ----
solverCfg_p  = 'nesl_utility/Solver Configuration';
elecRef_p    = 'fl_lib/Electrical/Electrical Elements/Electrical Reference';
dcSrc_p      = 'fl_lib/Electrical/Electrical Sources/DC Voltage Source';
mosfet_p     = 'ee_lib/Semiconductors & Converters/MOSFET (Ideal, Switching)';
resistor_p   = 'fl_lib/Electrical/Electrical Elements/Resistor';
inductor_p   = 'ee_lib/Passive/Inductor';
capacitor_p  = 'fl_lib/Electrical/Electrical Elements/Capacitor';
xfmr_p       = 'fl_lib/Electrical/Electrical Elements/Ideal Transformer';
vsensor_p    = 'fl_lib/Electrical/Electrical Sensors/Voltage Sensor';
psToSl_p     = 'nesl_utility/PS-Simulink Converter';
slToPs_p     = 'nesl_utility/Simulink-PS Converter';

load_system('fl_lib'); load_system('ee_lib'); load_system('nesl_utility');

%% ---- Solver Configuration + top-level Electrical Reference (required once) ----
add_block(solverCfg_p, [modelName '/Solver Configuration'], 'Position', [40 20 90 60]);
add_block(elecRef_p, [modelName '/Ground1'], 'Position', [40 90 70 120]);

%% ---- Primary DC source ----
add_block(dcSrc_p, [modelName '/Vdc_primary'], 'Position', [40 260 90 310]);
try, set_param([modelName '/Vdc_primary'], 'v', '400'); catch, end

add_block('simulink/Sources/Step', [modelName '/Step1'], ...
    'Position', [40 380 90 410], 'Time', '0.05');

%% ---- Primary + secondary full bridges: Q1-Q8 ----
Qpos = struct( ...
    'Q1',[220 120 260 180], 'Q2',[340 120 380 180], ...
    'Q3',[220 340 260 400], 'Q4',[340 340 380 400], ...
    'Q5',[820 120 860 180], 'Q6',[940 120 980 180], ...
    'Q7',[820 340 860 400], 'Q8',[940 340 980 400]);
Qnames = fieldnames(Qpos);
for i = 1:numel(Qnames)
    name = Qnames{i};
    add_block(mosfet_p, [modelName '/' name], 'Position', Qpos.(name));
end

%% ---- Leakage inductor, transformer, output stage ----
add_block(inductor_p, [modelName '/Lleak'], 'Position', [460 260 520 300]);
try, set_param([modelName '/Lleak'], 'l', '50e-6'); catch, end

add_block(xfmr_p, [modelName '/Xfmr'], 'Position', [600 240 680 320]);

add_block(capacitor_p, [modelName '/Cout'], 'Position', [1080 200 1120 260]);
try, set_param([modelName '/Cout'], 'c', '470e-6'); catch, end

add_block(resistor_p, [modelName '/Rload'], 'Position', [1160 200 1200 260]);
try, set_param([modelName '/Rload'], 'r', '20'); catch, end

add_block(vsensor_p, [modelName '/Vout_sensor'], 'Position', [1240 150 1280 190]);
add_block(psToSl_p, [modelName '/PS2SL_Vout'], 'Position', [1300 150 1340 190]);
add_block('simulink/Sinks/Scope', [modelName '/Scope'], 'Position', [1380 150 1420 190]);
add_line(modelName, 'PS2SL_Vout/1', 'Scope/1', 'autorouting', 'on');

%% ---- Control loop: PI + phase-shift PWM generator ----
add_block('simulink/Sources/Constant', [modelName '/Vref'], ...
    'Position', [40 560 80 590], 'Value', '300');
add_block('simulink/Math Operations/Sum', [modelName '/Sum_err'], ...
    'Position', [140 555 170 595], 'Inputs', '+-');
add_block('simulink/Continuous/PID Controller', [modelName '/PI_controller'], ...
    'Position', [220 555 280 595], 'P', '0.5', 'I', '20', 'Controller', 'PI');

add_block('simulink/User-Defined Functions/MATLAB Function', ...
    [modelName '/generatePWM'], 'Position', [420 540 560 620]);
add_block('simulink/Sources/Clock', [modelName '/Clock1'], ...
    'Position', [420 630 450 660]);

add_block('simulink/Logic and Bit Operations/Logical Operator', ...
    [modelName '/NOT_A'], 'Position', [660 500 700 530], 'Operator', 'NOT');
add_block('simulink/Logic and Bit Operations/Logical Operator', ...
    [modelName '/NOT_B'], 'Position', [660 620 700 650], 'Operator', 'NOT');

% Wire the control loop
add_line(modelName, 'Vref/1', 'Sum_err/1', 'autorouting', 'on');
add_line(modelName, 'PS2SL_Vout/1', 'Sum_err/2', 'autorouting', 'on');
add_line(modelName, 'Sum_err/1', 'PI_controller/1', 'autorouting', 'on');
add_line(modelName, 'PI_controller/1', 'generatePWM/1', 'autorouting', 'on');
add_line(modelName, 'Clock1/1', 'generatePWM/2', 'autorouting', 'on');
add_line(modelName, 'generatePWM/1', 'NOT_A/1', 'autorouting', 'on');
add_line(modelName, 'generatePWM/2', 'NOT_B/1', 'autorouting', 'on');

%% ---- Goto/From tags for A / notA / B / notB (Simulink logic level) ----
gateNames = {'A','notA','B','notB'};
gotoPos = struct('A',[760 500 800 520], 'notA',[760 540 800 560], ...
                  'B',[760 620 800 640], 'notB',[760 660 800 680]);
for i = 1:numel(gateNames)
    g = gateNames{i};
    add_block('simulink/Signal Routing/Goto', [modelName '/Goto_' g], ...
        'GotoTag', g, 'Position', gotoPos.(g));
end
add_line(modelName, 'generatePWM/1', 'Goto_A/1', 'autorouting', 'on');
add_line(modelName, 'NOT_A/1', 'Goto_notA/1', 'autorouting', 'on');
add_line(modelName, 'generatePWM/2', 'Goto_B/1', 'autorouting', 'on');
add_line(modelName, 'NOT_B/1', 'Goto_notB/1', 'autorouting', 'on');

%% ---- One Simulink-PS Converter per unique gate signal (fans out physically to 2 MOSFETs each) ----
convPos = struct('A',[900 500 940 530], 'notA',[900 550 940 580], ...
                  'B',[900 610 940 640], 'notB',[900 660 940 690]);
for i = 1:numel(gateNames)
    g = gateNames{i};
    convName = [modelName '/SL2PS_' g];
    add_block(slToPs_p, convName, 'Position', convPos.(g));
    fromName = [modelName '/From_' g];
    add_block('simulink/Signal Routing/From', fromName, ...
        'GotoTag', g, 'Position', [convPos.(g)(1)-60 convPos.(g)(2) convPos.(g)(1)-20 convPos.(g)(2)+20]);
    add_line(modelName, ['From_' g '/1'], ['SL2PS_' g '/1'], 'autorouting', 'on');
end

save_system(modelName);

%% ---- MATLAB Function code: phase-shift PWM generator ----
mfBlockPath = [modelName '/generatePWM'];
rt = sfroot;
chart = find(rt, '-isa', 'Stateflow.EMChart', 'Path', mfBlockPath);
if ~isempty(chart)
    chart(1).Script = sprintf([ ...
        'function [pwmPrimary, pwmSecondary] = generatePWM(control_signal, time)\n' ...
        '%% Phase-shift control for a Dual Active Bridge.\n' ...
        '%% control_signal (from PI controller) sets the phase shift\n' ...
        '%% (in seconds) between primary and secondary bridge switching.\n' ...
        '\n' ...
        'fsw = 10000;              %% switching frequency, Hz\n' ...
        'T   = 1/fsw;\n' ...
        '\n' ...
        'phaseShift = max(min(control_signal, T/2), -T/2);\n' ...
        '\n' ...
        'tPrimary   = mod(time, T);\n' ...
        'pwmPrimary = tPrimary < T/2;\n' ...
        '\n' ...
        'tSecondary   = mod(time - phaseShift, T);\n' ...
        'pwmSecondary = tSecondary < T/2;\n' ...
        'end\n']);
else
    fprintf('Note: could not auto-populate generatePWM code. Double-click the block and paste the phase-shift logic manually.\n');
end

save_system(modelName);
fprintf('\nModel "%s.slx" created in %s\n\n', modelName, pwd);
fprintf(['REMAINING MANUAL WIRING (all physical/electrical ports -- the\n' ...
         'small triangular pins in your screenshot):\n' ...
         '  1. Ground1 -> Vdc_primary (-) terminal, and to the Q1-Q4 bridge midpoints as needed\n' ...
         '  2. Vdc_primary -> Q1/Q2 drains, Q3/Q4 sources (per your original diagram)\n' ...
         '  3. Q1/Q3 midpoint and Q2/Q4 midpoint -> Lleak -> Xfmr primary winding\n' ...
         '  4. Xfmr secondary winding -> Q5/Q7 and Q6/Q8 bridge midpoints\n' ...
         '  5. Q5-Q8 bridge -> Cout -> Rload -> Vout_sensor (+/-)\n' ...
         '  6. Each SL2PS_<tag> block''s PHYSICAL output -> the Gate pin of its\n' ...
         '     MOSFETs: A->Q1,Q4 | notA->Q2,Q3 | B->Q5,Q8 | notB->Q6,Q7\n' ...
         '  7. Solver Configuration block needs no wire (its port auto-attaches\n' ...
         '     to the same network) -- just make sure it touches the circuit.\n\n' ...
         'All control-signal wiring (PI loop, PWM generator, NOT gates,\n' ...
         'Goto/From tags, Simulink-PS converter inputs) is already done.\n']);
