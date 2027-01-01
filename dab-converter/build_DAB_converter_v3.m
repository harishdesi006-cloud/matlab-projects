%% build_DAB_converter_v3.m
% Programmatically builds and FULLY WIRES a Dual Active Bridge (DAB) DC-DC
% converter using Simscape Electrical Foundation / ee_lib blocks for R2025b.
%
% Topology (400 V DC input -> 300 V DC regulated output, fsw = 10 kHz):
%   Vdc_primary -> Primary H-bridge (Q1-Q4) -> Lleak -> Ideal Transformer (1:1)
%               -> Secondary H-bridge (Q5-Q8) -> Cout || Rload -> Vout_sensor
%
% Gate drive (single phase-shift control):
%   Primary diagonal pair   (Q1, Q4) <- A    | (Q2, Q3) <- notA
%   Secondary diagonal pair (Q5, Q8) <- B    | (Q6, Q7) <- notB
%
% Control loop:
%   Vref (300 V) - Vout -> PI -> phaseShift (clamped to [0, T/4])
%   -> generatePWM(phaseShift, time) -> Goto/From -> SL2PS -> MOSFET gates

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

%% ---- Solver settings (variable-step stiff solver for switching Simscape) ----
set_param(modelName, ...
    'SolverType', 'Variable-step', ...
    'Solver',     'ode23t', ...
    'MaxStep',    '2e-6', ...
    'RelTol',     '1e-3', ...
    'StopTime',   '0.025');

%% ---- Confirmed R2025b block paths ----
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

%% ---- Power Stage Blocks ----
% Primary DC source, Solver Configuration, and Primary Electrical Reference
add_block(dcSrc_p, [modelName '/Vdc_primary'], 'Position', [70 230 110 290]);
try, set_param([modelName '/Vdc_primary'], 'v0', '400'); catch, end
try, set_param([modelName '/Vdc_primary'], 'v', '400'); catch, end

add_block(solverCfg_p, [modelName '/Solver_Config'], 'Position', [20 350 75 390]);
add_block(elecRef_p,   [modelName '/Ground_Primary'], 'Position', [120 385 155 415]);

% Primary H-bridge: Q1 (top-left), Q2 (top-right), Q3 (bottom-left), Q4 (bottom-right)
Qpos = struct( ...
    'Q1', [220 130 265 190], 'Q2', [350 130 395 190], ...
    'Q3', [220 310 265 370], 'Q4', [350 310 395 370], ...
    'Q5', [760 130 805 190], 'Q6', [890 130 935 190], ...
    'Q7', [760 310 805 370], 'Q8', [890 310 935 370]);
Qnames = fieldnames(Qpos);
for i = 1:numel(Qnames)
    add_block(mosfet_p, [modelName '/' Qnames{i}], 'Position', Qpos.(Qnames{i}));
    % Set gate threshold below 1 V logic level and small realistic on-resistance
    try, set_param([modelName '/' Qnames{i}], 'Vth', '0.5', 'Rds', '0.01', 'Goff', '1e-5'); catch, end
end

% Leakage inductor & Ideal Transformer (1:1)
add_block(inductor_p, [modelName '/Lleak'], 'Position', [465 225 535 260]);
try, set_param([modelName '/Lleak'], 'l', '50e-6'); catch, end
try, set_param([modelName '/Lleak'], 'r', '0.05'); catch, end

add_block(xfmr_p, [modelName '/Xfmr'], 'Position', [590 215 680 305]);

% Secondary DC output stage (Cout || Rload || Vout_sensor) + Secondary Reference
add_block(capacitor_p, [modelName '/Cout'], ...
    'Position', [1025 215 1075 275], 'Orientation', 'down');
try, set_param([modelName '/Cout'], 'c', '100e-6'); catch, end
try, set_param([modelName '/Cout'], 'r', '0.05'); catch, end

add_block(resistor_p, [modelName '/Rload'], ...
    'Position', [1120 215 1170 275], 'Orientation', 'down');
try, set_param([modelName '/Rload'], 'R', '20'); catch, end
try, set_param([modelName '/Rload'], 'r', '20'); catch, end

add_block(vsensor_p, [modelName '/Vout_sensor'], ...
    'Position', [1220 215 1270 275], 'Orientation', 'down');
add_block(elecRef_p, [modelName '/Ground_Secondary'], 'Position', [1033 385 1068 415]);

% PS-to-Simulink converter, Scope, and Workspace logging
add_block(psToSl_p, [modelName '/PS2SL_Vout'], 'Position', [1370 225 1410 265]);
add_block('simulink/Signal Routing/Mux', [modelName '/Mux_V'], ...
    'Inputs', '2', 'Position', [1465 205 1475 255]);
add_block('simulink/Sinks/Scope', [modelName '/Vout_Scope'], 'Position', [1515 210 1555 250]);
add_block('simulink/Sinks/To Workspace', [modelName '/Log_Vout'], ...
    'VariableName', 'vout_dab', 'SaveFormat', 'Timeseries', ...
    'Position', [1505 275 1575 305]);

%% ---- Gate Signal From -> SL2PS converters (placed neatly near bridges) ----
gateNames = {'A','notA','B','notB'};
sl2psPos = struct( ...
    'A',    [160 465 195 490], ...
    'notA', [290 465 325 490], ...
    'B',    [700 465 735 490], ...
    'notB', [830 465 865 490]);
for i = 1:numel(gateNames)
    g = gateNames{i};
    p = sl2psPos.(g);
    add_block('simulink/Signal Routing/From', [modelName '/From_' g], ...
        'GotoTag', g, 'ShowName', 'off', ...
        'Position', [p(1)-60 p(2)+3 p(1)-15 p(2)+22]);
    add_block(slToPs_p, [modelName '/SL2PS_' g], ...
        'Position', p);
    add_line(modelName, ['From_' g '/1'], ['SL2PS_' g '/1'], 'autorouting', 'on');
end

%% ---- Control Loop: Vref -> PI -> Saturation -> generatePWM -> Goto ----
add_block('simulink/Sources/Constant', [modelName '/Vref'], ...
    'Value', '300', 'Position', [40 565 80 595]);
add_block('simulink/Math Operations/Sum', [modelName '/Sum_err'], ...
    'Inputs', '+-', 'Position', [140 560 170 600]);
add_block('simulink/Continuous/PID Controller', [modelName '/PI_controller'], ...
    'Controller', 'PI', 'P', '5e-8', 'I', '5e-4', ...
    'LimitOutput', 'on', 'UpperSaturationLimit', '25e-6', 'LowerSaturationLimit', '0', ...
    'AntiWindupMode', 'clamping', ...
    'Position', [225 560 285 600]);

add_block('simulink/User-Defined Functions/MATLAB Function', ...
    [modelName '/generatePWM'], 'Position', [370 550 530 635]);
add_block('simulink/Sources/Clock', [modelName '/Clock1'], ...
    'Position', [290 608 320 638]);

% Populate MATLAB Function script BEFORE wiring so 2-in / 2-out ports exist
mfBlockPath = [modelName '/generatePWM'];
rt = sfroot;
chart = find(rt, '-isa', 'Stateflow.EMChart', 'Path', mfBlockPath);
if ~isempty(chart)
    chart(1).Script = sprintf([ ...
        'function [pwmPrimary, pwmSecondary] = generatePWM(control_signal, time)\n' ...
        '%% Single phase-shift control for a Dual Active Bridge (fsw = 10 kHz).\n' ...
        '%% control_signal sets phase shift (s) between primary & secondary bridges.\n' ...
        'fsw = 10000;\n' ...
        'T   = 1/fsw;\n' ...
        'phaseShift   = max(min(control_signal, T/4), -T/4);\n' ...
        'tPrimary     = mod(time, T);\n' ...
        'pwmPrimary   = double(tPrimary < T/2);\n' ...
        'tSecondary   = mod(time - phaseShift, T);\n' ...
        'pwmSecondary = double(tSecondary < T/2);\n' ...
        'end\n']);
end

add_block('simulink/Logic and Bit Operations/Logical Operator', ...
    [modelName '/NOT_A'], 'Operator', 'NOT', 'Position', [585 545 620 575]);
add_block('simulink/Signal Attributes/Data Type Conversion', ...
    [modelName '/ToDouble_notA'], 'OutDataTypeStr', 'double', 'ShowName', 'off', ...
    'Position', [638 548 678 572]);
add_block('simulink/Logic and Bit Operations/Logical Operator', ...
    [modelName '/NOT_B'], 'Operator', 'NOT', 'Position', [585 620 620 650]);
add_block('simulink/Signal Attributes/Data Type Conversion', ...
    [modelName '/ToDouble_notB'], 'OutDataTypeStr', 'double', 'ShowName', 'off', ...
    'Position', [638 623 678 647]);

gotoPos = struct( ...
    'A',    [705 515 750 535], ...
    'notA', [705 550 750 570], ...
    'B',    [705 590 750 610], ...
    'notB', [705 625 750 645]);
for i = 1:numel(gateNames)
    g = gateNames{i};
    add_block('simulink/Signal Routing/Goto', [modelName '/Goto_' g], ...
        'GotoTag', g, 'ShowName', 'off', 'Position', gotoPos.(g));
end

% Wire control loop (Simulink signals; Memory breaks algebraic loop)
add_block('simulink/Discrete/Memory', [modelName '/FB_Memory'], ...
    'Position', [1325 415 1355 445], 'Orientation', 'left', 'ShowName', 'off');
add_line(modelName, 'Vref/1',          'Sum_err/1',       'autorouting', 'on');
add_line(modelName, 'PS2SL_Vout/1',    'FB_Memory/1',     'autorouting', 'on');
add_line(modelName, 'FB_Memory/1',     'Sum_err/2',       'autorouting', 'on');
add_line(modelName, 'Sum_err/1',       'PI_controller/1', 'autorouting', 'on');
add_line(modelName, 'PI_controller/1', 'generatePWM/1',   'autorouting', 'on');
add_line(modelName, 'Clock1/1',        'generatePWM/2',   'autorouting', 'on');
add_line(modelName, 'generatePWM/1',   'Goto_A/1',        'autorouting', 'on');
add_line(modelName, 'generatePWM/1',   'NOT_A/1',         'autorouting', 'on');
add_line(modelName, 'NOT_A/1',         'ToDouble_notA/1', 'autorouting', 'on');
add_line(modelName, 'ToDouble_notA/1', 'Goto_notA/1',     'autorouting', 'on');
add_line(modelName, 'generatePWM/2',   'Goto_B/1',        'autorouting', 'on');
add_line(modelName, 'generatePWM/2',   'NOT_B/1',         'autorouting', 'on');
add_line(modelName, 'NOT_B/1',         'ToDouble_notB/1', 'autorouting', 'on');
add_line(modelName, 'ToDouble_notB/1', 'Goto_notB/1',     'autorouting', 'on');

% Wire scope & logging
add_line(modelName, 'Vref/1',       'Mux_V/1',      'autorouting', 'on');
add_line(modelName, 'PS2SL_Vout/1', 'Mux_V/2',      'autorouting', 'on');
add_line(modelName, 'Mux_V/1',      'Vout_Scope/1', 'autorouting', 'on');
add_line(modelName, 'PS2SL_Vout/1', 'Log_Vout/1',   'autorouting', 'on');

%% ---- Physical Electrical Wiring (Simscape Conserving Ports) ----
ph = @(blk) get_param([modelName '/' blk], 'PortHandles');
wire = @(p1, p2) add_line(modelName, p1, p2, 'autorouting', 'on');

% 1) Primary DC bus (+): Vdc_primary(+) -> Q1 Drain, Q2 Drain
wire(ph('Vdc_primary').LConn(1), ph('Q1').RConn(1));
wire(ph('Q1').RConn(1),          ph('Q2').RConn(1));

% 2) Primary DC bus (-): Vdc_primary(-) -> Q3 Source, Q4 Source, Ground_Primary, Solver_Config
wire(ph('Vdc_primary').RConn(1), ph('Q3').RConn(2));
wire(ph('Q3').RConn(2),          ph('Q4').RConn(2));
wire(ph('Vdc_primary').RConn(1), ph('Ground_Primary').LConn(1));
wire(ph('Ground_Primary').LConn(1), ph('Solver_Config').RConn(1));

% 3) Primary H-bridge legs -> Lleak -> Transformer primary (1+, 1-)
wire(ph('Q1').RConn(2), ph('Q3').RConn(1));       % Leg A midpoint
wire(ph('Q2').RConn(2), ph('Q4').RConn(1));       % Leg B midpoint
wire(ph('Q1').RConn(2), ph('Lleak').LConn(1));    % Leg A -> Lleak(+)
wire(ph('Lleak').RConn(1), ph('Xfmr').LConn(1));  % Lleak(-) -> Xfmr 1+
wire(ph('Q2').RConn(2), ph('Xfmr').LConn(2));     % Leg B -> Xfmr 1-

% 4) Transformer secondary (2+, 2-) -> Secondary H-bridge legs
wire(ph('Q5').RConn(2), ph('Q7').RConn(1));       % Sec Leg A midpoint
wire(ph('Q6').RConn(2), ph('Q8').RConn(1));       % Sec Leg B midpoint
wire(ph('Xfmr').RConn(1), ph('Q5').RConn(2));     % Xfmr 2+ -> Sec Leg A
wire(ph('Xfmr').RConn(2), ph('Q6').RConn(2));     % Xfmr 2- -> Sec Leg B

% 5) Secondary DC bus (+): Q5 Drain, Q6 Drain -> Cout(+), Rload(+), Vout_sensor(+)
wire(ph('Q5').RConn(1),   ph('Q6').RConn(1));
wire(ph('Q6').RConn(1),   ph('Cout').LConn(1));
wire(ph('Cout').LConn(1), ph('Rload').LConn(1));
wire(ph('Rload').LConn(1), ph('Vout_sensor').LConn(1));

% 6) Secondary DC bus (-): Q7 Source, Q8 Source -> Cout(-), Rload(-), Vout_sensor(-), Ground_Secondary
wire(ph('Q7').RConn(2),   ph('Q8').RConn(2));
wire(ph('Q8').RConn(2),   ph('Cout').RConn(1));
wire(ph('Cout').RConn(1), ph('Rload').RConn(1));
wire(ph('Rload').RConn(1), ph('Vout_sensor').RConn(2));
wire(ph('Cout').RConn(1), ph('Ground_Secondary').LConn(1));

% 7) Voltage sensor measurement -> PS2SL_Vout
wire(ph('Vout_sensor').RConn(1), ph('PS2SL_Vout').LConn(1));

% 8) Physical gate signals: A->Q1,Q4 | notA->Q2,Q3 | B->Q5,Q8 | notB->Q6,Q7
wire(ph('SL2PS_A').RConn(1),    ph('Q1').LConn(1));
wire(ph('SL2PS_A').RConn(1),    ph('Q4').LConn(1));
wire(ph('SL2PS_notA').RConn(1), ph('Q2').LConn(1));
wire(ph('SL2PS_notA').RConn(1), ph('Q3').LConn(1));
wire(ph('SL2PS_B').RConn(1),    ph('Q5').LConn(1));
wire(ph('SL2PS_B').RConn(1),    ph('Q8').LConn(1));
wire(ph('SL2PS_notB').RConn(1), ph('Q6').LConn(1));
wire(ph('SL2PS_notB').RConn(1), ph('Q7').LConn(1));

save_system(modelName);
fprintf('\nFully wired model "%s.slx" created in %s\n', modelName, pwd);
