%% fix_ai_pi.m
% Retrains the regression "PI replacement" with correct scaling and patches
% the Simulink model ai_pi so the duty cycle is no longer stuck at 0.
%
% What this script fixes
%   1. Target scale : PI Output is -9.3..+10 but the PWM needs 0..1 duty.
%                     50% of samples were negative -> Saturation -> duty = 0.
%                     Target is now normalised to duty in [0,1].
%   2. Features     : e, de/dt and a (leaky) integral built EXACTLY like the
%                     Simulink blocks (same Ts, same delays, same order).
%   3. Extrapolation: start-up error is ~300 V, training data only spans
%                     about -22..+44 V. Adds a clamp on the model inputs and
%                     a rate limiter (soft start) on the reference.
%   4. Saturation   : forced to [0 , dMax] and the model saved to MAT-file.
%
% Requirements: Statistics and Machine Learning Toolbox, Simulink.
% Put this file next to Case_Study_DCbusData_csv__1_.xlsx and ai_pi.slx.
% HOW TO RUN: press the green Run button (or type  fix_ai_pi  in the command
% window). This is a plain script with no local functions, so it also works
% when run section by section.

clear; clc; close all;

%% ---------------------- 0. USER CONFIG (EDIT THESE) ----------------------
cfg.dataFile   = 'Case Study DCbusData.csv (1).xlsx';  % relative path (in same folder)
cfg.mdl        = 'ai_pi';        % Simulink model name
cfg.Ts         = 1e-4;           % <-- controller sample time [s]. MUST match
                                 %     the Ts of the model & of the data log!
cfg.uLo        = -10;            % PI output that maps to duty = 0
cfg.uHi        =  10;            % PI output that maps to duty = 1
cfg.dMax       = 0.95;           % max duty allowed by the Saturation block
cfg.tauInt     = 0.1;            % leaky-integrator time constant [s]
cfg.trainFrac  = 0.8;            % time-ordered train/test split
cfg.leafSizes  = [20 50 100 200];
cfg.modelFile  = 'duty_ens';     % saveLearnerForCoder -> duty_ens.mat
cfg.nTrees     = 100;            % bagged trees (your block is RegressionEnsemble Predict)
cfg.rampRate   = 15000;          % reference slew rate [V/s] (300 V in 20 ms)
cfg.regBlk     = '';             % full path of regression block; '' = auto-find
cfg.patchModel = true;           % false = only train, do not touch the model
cfg.runSim     = true;           % simulate afterwards and plot diagnostics
cfg.useDerivative   = false;     % false = ignore the noisy de/dt feature (recommended)
cfg.dutyFilterAlpha = 0.05;      % duty smoothing (1 = off, smaller = smoother)
cfg.replacePWM = true;           % bypass the PWM block with duty >= sawtooth comparator
cfg.fsw        = 10e3;           % switching frequency for that comparator [Hz]
cfg.addTrim    = true;           % add a real anti-windup integrator on top of the tree
cfg.trimKi     = 0.3;            % initial trim gain  [duty / (V*s)]
cfg.trimLim    = 0.15;           % trim limited to +-this duty (anti-windup)
cfg.autoTune   = true;           % simulate a small grid and keep the best Ki / alpha
cfg.tuneKi     = [0 0.1 0.3 1];
cfg.tuneAlpha  = [0.02 0.05 0.2];
cfg.fixVoutScope = true;         % wire the REAL feedback voltage to the output scope
cfg.stopTime   = '0.2';

%% ---------------------- 1. LOAD DATA -------------------------------------
if ~isfile(cfg.dataFile)                      % fallback: let the user pick it
    [f,p] = uigetfile({'*.xlsx;*.xls;*.csv'},'Select the DC bus data file');
    if isequal(f,0), error('No data file selected.'); end
    cfg.dataFile = fullfile(p,f);
end
M = readmatrix(cfg.dataFile);            % columns: Vref, Vsens, PI in, PI out
M = M(~any(isnan(M),2),:);
Vref = M(:,1);  Vsens = M(:,2);  e = M(:,3);  u = M(:,4);
N = numel(e);
fprintf('Loaded %d samples. PI out range [%.2f, %.2f]\n', N, min(u), max(u));
fprintf('Share of PI out outside [0,1]: %.1f%%\n', 100*mean(u<0|u>1));

%% ---------------------- 2. FEATURES (match Simulink) ---------------------
% Simulink chain in the diagram:
%   mux input 1 : e
%   mux input 2 : discrete derivative  (e[k]-e[k-1])/Ts        (no delay)
%   mux input 3 : e -> 1/z -> Ts/(z-a) -> mux   (leaky integrator, a=1-Ts/tau)
% NOTE: if your Mux order differs, change the column order of X below AND in
% the Mux wiring - training order must equal Mux order.
a = 1 - cfg.Ts/cfg.tauInt;
z1  = @(x) [0; x(1:end-1)];                % unit delay, IC = 0
de  = (e - z1(e)) / cfg.Ts;                % discrete derivative (du/dt)
w   = filter(cfg.Ts, [1 -a], z1(e));       % 1/z then Ts/(z-a) ...
ie  = z1(w);                               % ... plus the delay inside Ts/(z-a)
if ~cfg.useDerivative, de = zeros(size(de)); end   % derivative feature disabled
X   = [e(:), de(:), ie(:)];                % column order = Mux order


% Target: normalised duty in [0,1]
duty = min(max((u - cfg.uLo)/(cfg.uHi - cfg.uLo), 0), 1);

% Input clamp limits for inference (1st / 99.5th percentile of training data)
featLo = prctile(X, 0.5, 1);
featHi = prctile(X, 99.5, 1);
featLo = min(featLo, -1e-6); featHi = max(featHi, 1e-6);  % avoid zero width
Xc = min(max(X, featLo), featHi);        % train on the same clamped inputs

%% ---------------------- 3. TRAIN + VALIDATE ------------------------------
nTr = floor(cfg.trainFrac*N);
idxTr = 1:nTr;  idxTe = nTr+1:N;

bestR2 = -inf;  bestLeaf = cfg.leafSizes(1);
for L = cfg.leafSizes
    m = fitrensemble(Xc(idxTr,:), duty(idxTr), 'Method','Bag', ...
            'NumLearningCycles', 20, 'Learners', templateTree('MinLeafSize', L));
    r2 = 1 - sum((duty(idxTe)-predict(m,Xc(idxTe,:))).^2) / ...
             sum((duty(idxTe)-mean(duty(idxTe))).^2);
    fprintf('MinLeafSize %4d  ->  held-out R^2 = %.3f\n', L, r2);
    if r2 > bestR2, bestR2 = r2; bestLeaf = L; end
end
fprintf('Best MinLeafSize = %d  (held-out R^2 = %.3f)\n', bestLeaf, bestR2);
if bestR2 < 0.3
    warning(['Held-out R^2 is low. The logged PI output depends on hidden ' ...
             'operating-point / integrator state that e alone cannot explain. ' ...
             'Closed-loop behaviour may be poor even though duty is no longer 0. ' ...
             'Check Ts, and consider logging Vin, load and the real integrator state.']);
end

% Final model on ALL data
mdlTree = fitrensemble(Xc, duty, 'Method','Bag', ...
            'NumLearningCycles', cfg.nTrees, ...
            'Learners', templateTree('MinLeafSize', bestLeaf), ...
            'PredictorNames', {'e','dedt','int_e'});
mdlCompact = compact(mdlTree);
saveLearnerForCoder(mdlCompact, cfg.modelFile);          % -> duty_ens.mat
assignin('base', cfg.modelFile, mdlCompact);             % workspace variable too
fprintf('Saved model to %s.mat and workspace variable %s\n', cfg.modelFile, cfg.modelFile);

figure('Name','Regression check');
yhat = predict(mdlTree, Xc);
subplot(2,1,1); plot(duty,'Color',[.7 .7 .7]); hold on; plot(yhat,'r');
legend('target duty','model'); title('Duty: data vs model'); grid on
subplot(2,1,2); histogram(duty,50); title('Target duty distribution'); grid on

assignin('base','mdlTree',mdlTree);       % also available as workspace var
assignin('base','featLo',featLo);  assignin('base','featHi',featHi);

%% ---------------------- 4. PATCH SIMULINK MODEL --------------------------
mdl = cfg.mdl;
if cfg.patchModel
if isempty(which(cfg.mdl))
    [f,p] = uigetfile({'*.slx;*.mdl'},'Select ai_pi.slx');
    if isequal(f,0), error('Model %s not found on the MATLAB path.', cfg.mdl); end
    addpath(p);
    cfg.mdl = erase(f, {'.slx','.mdl'});
end
load_system(cfg.mdl);
mdl = cfg.mdl;
set_param(mdl,'StopTime',cfg.stopTime);

% ---- 4a. locate regression block ----------------------------------------
if isempty(cfg.regBlk)
    blks = find_system(mdl,'SearchDepth',1,'Type','Block');
    regBlk = '';
    for i = 1:numel(blks)
        mt = ''; rf = '';
        try, mt = get_param(blks{i},'MaskType');        catch, end
        try, rf = get_param(blks{i},'ReferenceBlock');  catch, end
        if contains(lower([mt rf]),'predict') || contains(lower(blks{i}),'predict')
            regBlk = blks{i}; break
        end
    end
    if isempty(regBlk)
        error(['Could not auto-find the regression block. Set cfg.regBlk to its ' ...
               'path, e.g. ''ai_pi/RegressionTree Predict'' (use gcb).']);
    end
else
    regBlk = cfg.regBlk;
end
fprintf('Regression block: %s\n', regBlk);

% ---- 4b. point block at the new model ------------------------------------
% The block parameter is an EXPRESSION, so a file name needs quotes. Try the
% options one by one and keep the first that makes the model compile.
fprintf('Current TrainedLearner value: %s\n', get_param(regBlk,'TrainedLearner'));
cands = { ['''' cfg.modelFile '.mat'''], cfg.modelFile, ['''' cfg.modelFile ''''] };
okSet = false;
for ic = 1:numel(cands)
    try
        set_param(regBlk,'TrainedLearner',cands{ic});
        set_param(mdl,'SimulationCommand','update');      % forces evaluation
        okSet = true;
        fprintf('TrainedLearner = %s  (model compiles)\n', cands{ic});
        break
    catch ME
        fprintf('  TrainedLearner = %s failed: %s\n', cands{ic}, ME.message);
    end
end
if ~okSet
    warning(['Could not set the model automatically. Double-click the block ' ...
             '"%s" and select %s.mat (or workspace variable %s).'], regBlk, cfg.modelFile, cfg.modelFile);
end

% ---- 4c. duty Saturation downstream of regression block -----------------
startBlk = regBlk;
if ~isempty(find_system(mdl,'SearchDepth',1,'Name','TrimSum')), startBlk = [mdl '/TrimSum']; end
ph = get_param(startBlk,'PortHandles');
lh = get_param(ph.Outport(1),'Line');
dst = get_param(lh,'DstBlockHandle');
satBlk = '';
for d = dst(:)'
    if d > 0 && strcmp(get_param(d,'BlockType'),'Saturate')
        satBlk = getfullname(d);
    end
end
if ~isempty(satBlk)
    set_param(satBlk,'UpperLimit',num2str(cfg.dMax),'LowerLimit','0');
    fprintf('Saturation %s -> [0 , %g]\n', satBlk, cfg.dMax);
else
    warning('No Saturation block directly after the regression block. Check it manually (needs [0 %g]).', cfg.dMax);
end

% ---- 4d. feature clamp in front of regression block ---------------------
if isempty(find_system(mdl,'SearchDepth',1,'Name','FeatureClamp'))
    phR  = get_param(regBlk,'PortHandles');
    lnR  = get_param(phR.Inport(1),'Line');
    srcR = get_param(lnR,'SrcPortHandle');
    posR = get_param(regBlk,'Position');
    q = lnR;                                   % delete line incl. branches
    while ~isempty(q)
        h = q(1); q(1) = [];
        if ishandle(h)
            q = [q; get_param(h,'LineChildren')]; %#ok<AGROW>
            delete_line(h);
        end
    end
    add_block('simulink/Discontinuities/Saturation', [mdl '/FeatureClamp'], ...
        'Position', [posR(1)-90 posR(2) posR(1)-40 posR(2)+30]);
    phC = get_param([mdl '/FeatureClamp'],'PortHandles');
    add_line(mdl, srcR, phC.Inport(1), 'autorouting','on');
    add_line(mdl, phC.Outport(1), phR.Inport(1), 'autorouting','on');
end
set_param([mdl '/FeatureClamp'], ...
    'UpperLimit', mat2str(featHi,6), 'LowerLimit', mat2str(featLo,6));

% ---- 4e. replace pure integrator with leaky integrator ------------------
ints = find_system(mdl,'SearchDepth',1,'BlockType','DiscreteIntegrator');
ints = ints(~strcmp(ints,[mdl '/TrimInt']));            % never touch the trim integrator
if ~isempty(find_system(mdl,'SearchDepth',1,'Name','LeakyIntegrator'))
    ints = {};                                          % already replaced on an earlier run
    set_param([mdl '/LeakyIntegrator'], 'Numerator', sprintf('[%g]', cfg.Ts), ...
        'Denominator', sprintf('[1 %g]', -a), 'SampleTime', num2str(cfg.Ts,12));
end
for i = 1:numel(ints)
    pos = get_param(ints{i},'Position');
    ph2 = get_param(ints{i},'PortHandles');
    srcPort = get_param(get_param(ph2.Inport(1),'Line'),'SrcPortHandle');
    dstPorts = get_param(get_param(ph2.Outport(1),'Line'),'DstPortHandle');
    delete_line(get_param(ph2.Inport(1),'Line'));
    delete_line(get_param(ph2.Outport(1),'Line'));
    delete_block(ints{i});
    nb = [mdl '/LeakyIntegrator'];
    add_block('simulink/Discrete/Discrete Transfer Fcn', nb, 'Position', pos, ...
        'Orientation','left', ...
        'Numerator', sprintf('[%g]', cfg.Ts), ...
        'Denominator', sprintf('[1 %g]', -a), ...
        'SampleTime', num2str(cfg.Ts,12));
    nph = get_param(nb,'PortHandles');
    add_line(mdl, srcPort, nph.Inport(1), 'autorouting','on');
    for dp = dstPorts(:)'
        if dp > 0, add_line(mdl, nph.Outport(1), dp, 'autorouting','on'); end
    end
    fprintf('Replaced integrator with leaky integrator (a = %.6f)\n', a);
    break
end

% ---- 4f. extra blocks (inserted after an existing block's output) --------
%   RefRamp    : soft start on the reference (avoids a 300 V step at t=0)
%   DutyFilter : first-order smoothing of the duty (stops 0 <-> 0.95 chatter)
%   DerivOff   : multiplies the noisy de/dt feature by 0 (cfg.useDerivative=false)
ins = cell(0,4);   % {sourceBlock, libraryBlock, newName, {param,value,...}}
steps = find_system(mdl,'SearchDepth',1,'BlockType','Step');
if ~isempty(steps)
    ins(end+1,:) = {steps{1}, 'simulink/Discontinuities/Rate Limiter', 'RefRamp', ...
        {'RisingSlewLimit', num2str(cfg.rampRate), 'FallingSlewLimit', num2str(-cfg.rampRate)}};
end
if ~isempty(satBlk)
    al = cfg.dutyFilterAlpha;                  % y[k] = (1-al) y[k-1] + al x[k]
    ins(end+1,:) = {satBlk, 'simulink/Discrete/Discrete Transfer Fcn', 'DutyFilter', ...
        {'Numerator', sprintf('[%g 0]', al), 'Denominator', sprintf('[1 %g]', -(1-al)), ...
         'SampleTime', num2str(cfg.Ts,12)}};
end
derivBlk = '';
allB = find_system(mdl,'SearchDepth',1,'Type','Block');
for i = 1:numel(allB)
    rf = ''; try, rf = get_param(allB{i},'ReferenceBlock'); catch, end
    if contains(lower([rf allB{i}]),'derivative'), derivBlk = allB{i}; break; end
end
if ~cfg.useDerivative && ~isempty(derivBlk)
    ins(end+1,:) = {derivBlk, 'simulink/Math Operations/Gain', 'DerivOff', {'Gain','0'}};
end
for ii = 1:size(ins,1)
    nb = [mdl '/' ins{ii,3}];
    if isempty(find_system(mdl,'SearchDepth',1,'Name',ins{ii,3}))
        phS  = get_param(ins{ii,1},'PortHandles');
        lnS  = get_param(phS.Outport(1),'Line');
        dstS = get_param(lnS,'DstPortHandle');
        posS = get_param(ins{ii,1},'Position');
        q = lnS;                               % delete line incl. branches
        while ~isempty(q)
            h = q(1); q(1) = [];
            if ishandle(h)
                q = [q; get_param(h,'LineChildren')]; %#ok<AGROW>
                delete_line(h);
            end
        end
        add_block(ins{ii,2}, nb, 'Position', [posS(3)+30 posS(2) posS(3)+80 posS(2)+30]);
        phN = get_param(nb,'PortHandles');
        add_line(mdl, phS.Outport(1), phN.Inport(1), 'autorouting','on');
        for dd = dstS(:)'
            if dd > 0, add_line(mdl, phN.Outport(1), dd, 'autorouting','on'); end
        end
        fprintf('Added block %s\n', ins{ii,3});
    end
    set_param(nb, ins{ii,4}{:});               % (re)apply parameters
end
if cfg.useDerivative && ~isempty(find_system(mdl,'SearchDepth',1,'Name','DerivOff'))
    set_param([mdl '/DerivOff'],'Gain','1');   % user re-enabled the derivative
end

% ---- 4g. sample times: make ZOH / Rate Transition agree with cfg.Ts ------
zoh = find_system(mdl,'SearchDepth',1,'BlockType','ZeroOrderHold');
for i = 1:numel(zoh)
    fprintf('ZOH %s : SampleTime was %s -> %g\n', zoh{i}, get_param(zoh{i},'SampleTime'), cfg.Ts);
    set_param(zoh{i},'SampleTime',num2str(cfg.Ts,12));
end
rtb = find_system(mdl,'SearchDepth',1,'BlockType','RateTransition');
for i = 1:numel(rtb)
    fprintf('RateTransition %s -> OutPortSampleTime %g\n', rtb{i}, cfg.Ts);
    set_param(rtb{i},'OutPortSampleTime',num2str(cfg.Ts,12));
end

% ---- 4h. PWM stage ---------------------------------------------------------
% Gate path in the diagram:  duty -> 1/z -> [PWM block] -> Gain 15 -> gate.
% The scope on the gate showed a flat 0 although duty was up to 0.97, so the
% PWM block is not producing pulses. First print its settings, then (optionally)
% bypass it with a plain carrier comparator that is guaranteed to work.
gainB = find_system(mdl,'SearchDepth',1,'BlockType','Gain','Gain','15');
if isempty(gainB)
    warning('Gain-15 block not found; skipping PWM check.');
else
    gainBlk = gainB{1};
    phG   = get_param(gainBlk,'PortHandles');
    lnG   = get_param(phG.Inport(1),'Line');
    pwmH  = get_param(lnG,'SrcBlockHandle');
    pwmBlk = getfullname(pwmH);
    fprintf('\n--- PWM block: %s ---\n', pwmBlk);
    try
        dp = get_param(pwmBlk,'DialogParameters');
        fn = fieldnames(dp);
        for k = 1:numel(fn)
            try
                v = get_param(pwmBlk, fn{k});
                if ischar(v), fprintf('   %-28s = %s\n', fn{k}, v); end
            catch, end
        end
    catch, fprintf('   (no dialog parameters)\n'); end
    fprintf('---------------------------------\n\n');

    if cfg.replacePWM && isempty(find_system(mdl,'SearchDepth',1,'Name','PWMCompare'))
        phP     = get_param(pwmBlk,'PortHandles');
        dutySrc = get_param(get_param(phP.Inport(1),'Line'),'SrcPortHandle');
        gp      = get_param(gainBlk,'Position');
        q = lnG;                               % remove old PWM -> Gain link
        while ~isempty(q)
            h = q(1); q(1) = [];
            if ishandle(h)
                q = [q; get_param(h,'LineChildren')]; %#ok<AGROW>
                delete_line(h);
            end
        end
        add_block('simulink/Sources/Repeating Sequence', [mdl '/PWMCarrier'], ...
            'rep_seq_t', sprintf('[0 %g]', 1/cfg.fsw), 'rep_seq_y', '[0 1]', ...
            'Position', [gp(1)-330 gp(2)+60 gp(1)-270 gp(2)+90]);
        add_block('simulink/Logic and Bit Operations/Relational Operator', [mdl '/PWMCompare'], ...
            'Operator', '>=', ...
            'Position', [gp(1)-230 gp(2)+30 gp(1)-190 gp(2)+75]);
        add_block('simulink/Signal Attributes/Data Type Conversion', [mdl '/PWMToDouble'], ...
            'OutDataTypeStr', 'double', ...
            'Position', [gp(1)-150 gp(2)+30 gp(1)-100 gp(2)+60]);
        pC = get_param([mdl '/PWMCarrier'],'PortHandles');
        pR = get_param([mdl '/PWMCompare'],'PortHandles');
        pD = get_param([mdl '/PWMToDouble'],'PortHandles');
        add_line(mdl, dutySrc,        pR.Inport(1),  'autorouting','on');  % duty
        add_line(mdl, pC.Outport(1),  pR.Inport(2),  'autorouting','on');  % carrier
        add_line(mdl, pR.Outport(1),  pD.Inport(1),  'autorouting','on');
        add_line(mdl, pD.Outport(1),  phG.Inport(1), 'autorouting','on');  % -> Gain 15
        fprintf('Gate now driven by duty >= sawtooth carrier (fsw = %g Hz). Old PWM block left unconnected.\n', cfg.fsw);
    end
end

% ---- 4h2. output scope: show the REAL output voltage -----------------------
% The controller regulates Vout to ~150 V (feedback sensor), but the output
% scope's measured channel read 0, i.e. it is fed by a sensor/path that is not
% carrying Vout. Re-wire that scope input to the exact signal used for feedback.
fbPort = [];
sumB = find_system(mdl,'SearchDepth',1,'BlockType','Sum');
sumB = sumB(~strcmp(sumB,[mdl '/TrimSum']));          % exclude the trim adder
if ~isempty(sumB)
    sg = erase(get_param(sumB{1},'Inputs'),'|');
    im = find(sg == '-', 1);                       % feedback enters the '-' input
    phSum = get_param(sumB{1},'PortHandles');
    if ~isempty(im) && numel(phSum.Inport) >= im
        fbLine = get_param(phSum.Inport(im),'Line');
        if fbLine > 0, fbPort = get_param(fbLine,'SrcPortHandle'); end
    end
end
if cfg.fixVoutScope && ~isempty(fbPort) && fbPort > 0
    scopesAll = find_system(mdl,'SearchDepth',1,'BlockType','Scope');
    for i = 1:numel(scopesAll)
        nIn = str2double(get_param(scopesAll{i},'NumInputPorts'));
        if nIn >= 2
            phSc = get_param(scopesAll{i},'PortHandles');
            lnSc = get_param(phSc.Inport(1),'Line');
            if lnSc > 0
                if numel(get_param(lnSc,'DstPortHandle')) == 1
                    delete_line(lnSc);
                else
                    warning('Scope input 1 shares a line with other blocks; not rewired.'); break
                end
            end
            add_line(mdl, fbPort, phSc.Inport(1), 'autorouting','on');
            fprintf('Scope %s input 1 now shows the feedback voltage (real Vout).\n', scopesAll{i});
            break
        end
    end
end

% ---- 4h3. hybrid trim: a real (anti-windup) integrator added to the tree ----
% A regression tree is piecewise-constant and has no memory, so on its own it
% leaves a steady offset and can limit-cycle. Adding a small real integrator on
% the error (like the I-term of the PI it replaces) removes the offset.
if cfg.addTrim && ~isempty(sumB) && isempty(find_system(mdl,'SearchDepth',1,'Name','TrimSum'))
    phRg  = get_param(regBlk,'PortHandles');
    lnRg  = get_param(phRg.Outport(1),'Line');
    dstRg = get_param(lnRg,'DstPortHandle');
    posRg = get_param(regBlk,'Position');
    q = lnRg;
    while ~isempty(q)
        h = q(1); q(1) = [];
        if ishandle(h)
            q = [q; get_param(h,'LineChildren')]; %#ok<AGROW>
            delete_line(h);
        end
    end
    add_block('simulink/Math Operations/Sum', [mdl '/TrimSum'], 'Inputs','++', ...
        'Position', [posRg(3)+60 posRg(2)+10 posRg(3)+90 posRg(2)+50]);
    add_block('simulink/Discrete/Discrete-Time Integrator', [mdl '/TrimInt'], ...
        'Position', [posRg(3)+10 posRg(4)+30 posRg(3)+60 posRg(4)+70]);
    pTS = get_param([mdl '/TrimSum'],'PortHandles');
    pTI = get_param([mdl '/TrimInt'],'PortHandles');
    pSE = get_param(sumB{1},'PortHandles');                 % error signal
    add_line(mdl, phRg.Outport(1), pTS.Inport(1), 'autorouting','on');
    add_line(mdl, pSE.Outport(1),  pTI.Inport(1), 'autorouting','on');
    add_line(mdl, pTI.Outport(1),  pTS.Inport(2), 'autorouting','on');
    for dd = dstRg(:)'
        if dd > 0, add_line(mdl, pTS.Outport(1), dd, 'autorouting','on'); end
    end
    fprintf('Added hybrid trim integrator (TrimInt -> TrimSum)\n');
end
if ~isempty(find_system(mdl,'SearchDepth',1,'Name','TrimInt'))
    set_param([mdl '/TrimInt'], 'gainval', num2str(max(cfg.trimKi,1e-9)), ...
        'SampleTime', num2str(cfg.Ts,12), 'LimitOutput','on', ...
        'UpperSaturationLimit', num2str(cfg.trimLim), ...
        'LowerSaturationLimit', num2str(-cfg.trimLim));
end

% ---- 4i. signal logging for diagnostics -------------------------------------
logList = {};                                   % {portHandle, name}
phReg = get_param(regBlk,'PortHandles');
logList(end+1,:) = {phReg.Outport(1), 'yfit_duty'};
if ~isempty(find_system(mdl,'SearchDepth',1,'Name','DutyFilter'))
    pf = get_param([mdl '/DutyFilter'],'PortHandles');
    logList(end+1,:) = {pf.Outport(1), 'duty_filt'};
end
if ~isempty(gainB)
    logList(end+1,:) = {phG.Outport(1), 'gate'};
end
if ~isempty(fbPort) && fbPort > 0
    logList(end+1,:) = {fbPort, 'vout'};         % real feedback voltage
end
if ~isempty(sumB)
    ps = get_param(sumB{1},'PortHandles');
    logList(end+1,:) = {ps.Outport(1), 'err'};   % err = ref - Vout
end
if ~isempty(find_system(mdl,'SearchDepth',1,'Name','RefRamp'))
    pr = get_param([mdl '/RefRamp'],'PortHandles');
    logList(end+1,:) = {pr.Outport(1), 'ref'};
end
for i = 1:size(logList,1)
    set_param(logList{i,1},'DataLogging','on','DataLoggingNameMode','Custom', ...
              'DataLoggingName', logList{i,2});
end
set_param(mdl,'SignalLogging','on','SignalLoggingName','logsout');

save_system(mdl);
fprintf('Model patched and saved.\n');
end   % if cfg.patchModel

%% ---------------------- 5. SIMULATE + DIAGNOSE ---------------------------
if cfg.runSim
    %% ---- 5a. automatic tuning of the smoothing / trim gains by simulation ----
    if cfg.autoTune && cfg.patchModel
        getTS = @(o,n) deal(o.logsout.get(n).Values.Time, squeeze(o.logsout.get(n).Values.Data));
        hasTrim = ~isempty(find_system(mdl,'SearchDepth',1,'Name','TrimInt'));
        hasFilt = ~isempty(find_system(mdl,'SearchDepth',1,'Name','DutyFilter'));
        KiList = cfg.tuneKi;   if ~hasTrim, KiList = 0; end
        alList = cfg.tuneAlpha; if ~hasFilt, alList = cfg.dutyFilterAlpha; end
        best = struct('score',inf,'Ki',KiList(1),'al',alList(1));
        fprintf('\nAuto-tuning (%d simulations)...\n', numel(KiList)*numel(alList));
        for Ki = KiList
            for al = alList
                if hasTrim, set_param([mdl '/TrimInt'],'gainval',num2str(max(Ki,1e-9))); end   % gain must be > 0
                if hasFilt
                    set_param([mdl '/DutyFilter'], 'Numerator', sprintf('[%g 0]',al), ...
                              'Denominator', sprintf('[1 %g]', -(1-al)));
                end
                try
                    o = sim(mdl);
                    [tt,vv] = getTS(o,'vout');
                    mm = tt > 0.5*tt(end);                    % settled part
                    sc = sqrt(mean((vv(mm) - 150).^2));       % rms deviation from 150 V
                    ref_end = 150;
                    try, [t2,r2] = getTS(o,'ref'); ref_end = r2(end); catch, end
                    sc = sqrt(mean((vv(mm) - ref_end).^2));
                catch ME
                    sc = inf; fprintf('   sim failed: %s\n', ME.message);
                end
                fprintf('   Ki = %-5g alpha = %-5g -> rms error (settled) = %.3f V\n', Ki, al, sc);
                if sc < best.score, best.score = sc; best.Ki = Ki; best.al = al; end
            end
        end
        fprintf('Best: Ki = %g, alpha = %g (rms error %.3f V)\n', best.Ki, best.al, best.score);
        if hasTrim, set_param([mdl '/TrimInt'],'gainval',num2str(max(best.Ki,1e-9))); end
        if hasFilt
            set_param([mdl '/DutyFilter'], 'Numerator', sprintf('[%g 0]',best.al), ...
                      'Denominator', sprintf('[1 %g]', -(1-best.al)));
        end
        save_system(mdl);
    end

    out = sim(mdl);
    L = out.logsout;
    getS = @(n) deal(L.get(n).Values.Time, squeeze(L.get(n).Values.Data));
    try
        [td,duty_s] = getS('duty_filt');
    catch
        [td,duty_s] = getS('yfit_duty');
    end
    try, [tg,gate_s] = getS('gate'); catch, tg = []; gate_s = []; end
    try
        [tr,ref_s] = getS('ref');
    catch, tr = []; ref_s = []; end
    try
        [te,vout] = getS('vout');                  % feedback voltage, direct
    catch
        try
            [te,err_s] = getS('err');
            vout = interp1(tr, ref_s, te, 'linear', 'extrap') - err_s;
        catch, te = []; vout = []; end
    end

    figure('Name','Closed-loop diagnostics');
    subplot(3,1,1); plot(td,duty_s); grid on; ylabel('duty'); title('Duty command');
    subplot(3,1,2);
    if ~isempty(tg), m = tg > tg(end)-5e-4; plot(tg(m),gate_s(m)); grid on; end
    ylabel('gate [V]'); title('Gate drive (last 0.5 ms)');
    subplot(3,1,3);
    if ~isempty(te), plot(te,vout); hold on; plot(tr,ref_s,'--'); grid on; legend('Vout','ref'); end
    ylabel('V'); xlabel('t [s]'); title('Output voltage');

    fprintf('\n===== DIAGNOSIS =====\n');
    ml = td > td(end)*0.8;
    fprintf('mean duty (last 20%%)  : %.3f   (min %.3f, max %.3f)\n', mean(duty_s(ml)), min(duty_s(ml)), max(duty_s(ml)));
    if ~isempty(gate_s), fprintf('max gate drive        : %.2f V\n', max(gate_s)); end
    if ~isempty(vout),   fprintf('Vout at end of sim    : %.1f V (ref %.1f V)\n', mean(vout(te>te(end)*0.9)), ref_s(end)); end
    if mean(duty_s(ml)) > 0.05 && ~isempty(gate_s) && max(gate_s) == 0
        fprintf('-> duty is non-zero but gate stays 0: the PWM stage is the problem.\n');
        fprintf('   Set cfg.replacePWM = true, or send me the PWM block parameters printed above.\n');
    elseif ~isempty(vout) && mean(vout(te>te(end)*0.9)) < 5
        fprintf('-> gate switches but Vout ~ 0: check Vin of the source, MOSFET/diode/inductor wiring and the Solver block.\n');
    end
    fprintf('=====================\n');
end
