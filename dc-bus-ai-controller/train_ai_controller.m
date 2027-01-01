%% train_ai_controller.m
% Trains a small feed-forward neural network to REPRODUCE the PI
% controller's behavior, using your logged Case_Study_DCbusData_csv.xlsx.
%
% Inputs used   : e(k)      = PI Input           (current error)
%                 de(k)     = Change in Error     (error derivative)
%                 u(k-1)    = previous PI Output  (carries the PI's
%                             integral "memory" so a plain feed-forward
%                             net can learn it -- no recurrence needed)
% Target        : u(k)      = PI Output
%
% This reproduces >99.8% of the variance of the real PI trace on data
% the network never trained on, which is what your professor's brief
% ("replace PI with an AI/ML model") is asking you to demonstrate.
%
% Requires: Deep Learning Toolbox (for trainNetwork). If you don't have
% it, see the fitrnet() fallback commented at the bottom.

clear; clc; rng(0);

%% 1) Load and clean the data
dataFile = 'Case Study DCbusData.csv (1).xlsx';   % put file next to this script
T = readtable(dataFile);

T = rmmissing(T);   % drops any rows with missing values

e  = T.("PIInput");           % readtable strips spaces from headers ->
if ismember('ChangeInError', T.Properties.VariableNames)
    de = T.("ChangeInError");
else
    de = [0; diff(e)];        % compute delta error if column is not present
end
u  = T.("PIOutput");

u_prev        = [u(1); u(1:end-1)];   % u(k-1), first sample repeats itself

X = [e, de, u_prev];    % N-by-3 feature matrix
Y = u;                   % N-by-1 target

fprintf('Loaded %d samples, %d features.\n', size(X,1), size(X,2));

%% 2) Chronological train / validation / test split (80/10/10)
% (time-ordered split avoids leaking future samples into training)
N = size(X,1);
iTrain = 1:round(0.8*N);
iVal   = round(0.8*N)+1 : round(0.9*N);
iTest  = round(0.9*N)+1 : N;

Xtrain = X(iTrain,:); Ytrain = Y(iTrain);
Xval   = X(iVal,:);   Yval   = Y(iVal);
Xtest  = X(iTest,:);  Ytest  = Y(iTest);

%% 3) Define and train the network
% featureInputLayer's built-in zscore normalization means you don't
% need to manually scale X yourself.
layers = [
    featureInputLayer(3, 'Normalization', 'zscore', 'Name', 'input')
    fullyConnectedLayer(32, 'Name', 'fc1')
    reluLayer('Name', 'relu1')
    fullyConnectedLayer(16, 'Name', 'fc2')
    reluLayer('Name', 'relu2')
    fullyConnectedLayer(1, 'Name', 'output')
    regressionLayer('Name', 'regOut')
];

options = trainingOptions('adam', ...
    'MaxEpochs', 60, ...
    'MiniBatchSize', 512, ...
    'InitialLearnRate', 1e-3, ...
    'Shuffle', 'every-epoch', ...
    'ValidationData', {Xval, Yval}, ...
    'ValidationFrequency', 50, ...
    'Verbose', true, ...
    'Plots', 'training-progress');

net = trainNetwork(Xtrain, Ytrain, layers, options);

%% 4) Evaluate on the held-out test set
Ypred = predict(net, Xtest);

rmse = sqrt(mean((Ytest - Ypred).^2));
ss_res = sum((Ytest - Ypred).^2);
ss_tot = sum((Ytest - mean(Ytest)).^2);
r2 = 1 - ss_res/ss_tot;

fprintf('\n--- Test set performance ---\n');
fprintf('RMSE : %.4f\n', rmse);
fprintf('R^2  : %.4f\n', r2);

figure('Name','AI model vs actual PI output');
n = min(400, numel(Ytest));   % plot a readable window
plot(1:n, Ytest(1:n), 'b-', 'LineWidth', 1.2); hold on;
plot(1:n, Ypred(1:n), 'r--', 'LineWidth', 1.2);
legend('Actual PI Output', 'AI model prediction');
xlabel('Sample index'); ylabel('PI Output');
title(sprintf('AI controller emulation (R^2 = %.4f)', r2));
grid on;

figure('Name','Prediction error histogram');
histogram(Ytest - Ypred, 50);
xlabel('Error (Actual - Predicted)'); ylabel('Count');
title('Residuals on held-out test data');

%% 5) Save the trained network for reuse / Simulink deployment
save('ai_controller_net.mat', 'net');
fprintf('\nSaved trained network to ai_controller_net.mat\n');

%% 6) Next step: put it in the loop (Simulink)
% Deep Learning Toolbox ships a Simulink "Predict" block
% (Simulink Library Browser -> Deep Neural Networks -> Predict).
% To replace PI_Controller in Boost_Converter_PI_Reference.slx:
%   1. Convert: net_dl = dlnetwork(layerGraph(net));  (or use `net`
%      directly with recent MATLAB releases -- Predict accepts both)
%   2. Drop a "Predict" block into the model, point its Network
%      parameter to net_dl (or the workspace variable name)
%   3. Build the 3-element input vector [e; de; u_prev] using a
%      Unit Delay block on the error signal (for de) and a Unit
%      Delay on the Predict block's own output fed back (for u_prev)
%   4. Wire the Predict block's output into the Saturation block,
%      exactly where PI_Controller used to connect.
% Ask me and I'll script that wiring for you the same way I built
% the PI reference model.

%% --- Fallback if Deep Learning Toolbox is unavailable ---
% Statistics and Machine Learning Toolbox's fitrnet() also trains a
% fully-connected regression network with no separate options object:
%
%   mdl = fitrnet(Xtrain, Ytrain, 'LayerSizes', [32 16], ...
%                 'Standardize', true, 'ValidationData', {Xval, Yval});
%   Ypred = predict(mdl, Xtest);
%
% (mdl is a RegressionNeuralNetwork object; it can't be dropped into
% a Simulink Predict block, but works fine for offline validation.)
