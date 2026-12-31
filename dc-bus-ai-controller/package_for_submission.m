%% package_for_submission.m
% Bundles everything your professor needs into ONE zip file you can e-mail.
%
% Run this in the SAME MATLAB session right after fix_ai_pi.m finished
% (so the workspace still contains duty_ens and the simulation results),
% with the current folder = the folder that holds ai_pi.slx.
%
% Result:  ai_pi_submission.zip   (check its size: Gmail limit 25 MB, Outlook ~20 MB)

clear figs; clc;
cfg.mdl     = 'ai_pi';
cfg.dataXls = 'D:\vit\sem3\AI\Case Study DCbusData.csv (1).xlsx';   % training data
cfg.script  = 'fix_ai_pi.m';
cfg.folder  = 'ai_pi_submission';

if exist(cfg.folder,'dir'), rmdir(cfg.folder,'s'); end
mkdir(cfg.folder);

%% 1. save the model + the regression model it needs ------------------------
% The RegressionEnsemble Predict block reads the workspace variable 'duty_ens'.
% Save it so the model also works on another computer.
if evalin('base','exist(''duty_ens'',''var'')')
    duty_ens = evalin('base','duty_ens');               %#ok<NASGU>
    save(fullfile(cfg.folder,'duty_ens_ws.mat'),'duty_ens');
else
    warning('Workspace variable duty_ens not found. Run fix_ai_pi.m first.');
end
if isfile('duty_ens.mat'), copyfile('duty_ens.mat', cfg.folder); end

% Make the model load that variable automatically when it is opened.
try
    set_param(cfg.mdl,'PreLoadFcn', ...
        'try, load(''duty_ens_ws.mat''); catch, warning(''Run: load duty_ens_ws.mat''); end');
catch ME
    warning('Could not set PreLoadFcn: %s', ME.message);
end
save_system(cfg.mdl);                                   % latest version + callback on disk
copyfile(which(cfg.mdl), cfg.folder);

%% 2. scripts and data -----------------------------------------------------
if isfile(cfg.script), copyfile(cfg.script, cfg.folder); end
if isfile(cfg.dataXls), copyfile(cfg.dataXls, cfg.folder); end

%% 3. figures as PNG --------------------------------------------------------
figs = findall(groot,'Type','figure');
for k = 1:numel(figs)
    nm = figs(k).Name;
    if isempty(nm), nm = sprintf('figure_%d',k); end
    nm = regexprep(nm,'[^\w]','_');
    try
        exportgraphics(figs(k), fullfile(cfg.folder,[nm '.png']), 'Resolution',200);
    catch
        saveas(figs(k), fullfile(cfg.folder,[nm '.png']));
    end
end

% clean Vout-vs-reference plot (uses variables left by fix_ai_pi.m)
if evalin('base','exist(''te'',''var'') && exist(''vout'',''var'')')
    te = evalin('base','te'); vout = evalin('base','vout');
    f = figure('Visible','off');
    plot(te, vout, 'LineWidth',1.2); hold on; yline(150,'--r','Reference 150 V');
    grid on; xlabel('Time [s]'); ylabel('V_{out} [V]');
    title('Buck converter output with regression-based controller');
    exportgraphics(f, fullfile(cfg.folder,'Vout_vs_reference.png'),'Resolution',200);
    close(f);
end

%% 4. README ----------------------------------------------------------------
fid = fopen(fullfile(cfg.folder,'README.txt'),'w');
fprintf(fid, [ ...
 'Regression-based voltage controller for a DC-DC buck converter (Simulink)\n\n' ...
 'Files\n' ...
 '  ai_pi.slx            Simulink model (buck converter + regression controller)\n' ...
 '  duty_ens_ws.mat      trained bagged-tree regression model (workspace variable duty_ens)\n' ...
 '  fix_ai_pi.m          MATLAB script: trains the model on the DC-bus data and patches ai_pi\n' ...
 '  *.xlsx               training data (Vref, Vsensed, PI input, PI output)\n' ...
 '  *.png                result plots\n\n' ...
 'How to run\n' ...
 '  1. Put all files in one folder and make it the MATLAB current folder.\n' ...
 '  2. load duty_ens_ws.mat      (loaded automatically when ai_pi opens)\n' ...
 '  3. Open ai_pi.slx and press Run (stop time 0.2 s).\n' ...
 '  To retrain: edit cfg.dataFile in fix_ai_pi.m and run it.\n\n' ...
 'Needs: MATLAB, Simulink, Simscape Electrical, Statistics and Machine Learning Toolbox.\n']);
fclose(fid);

%% 5. zip --------------------------------------------------------------------
zip([cfg.folder '.zip'], cfg.folder);
d = dir([cfg.folder '.zip']);
fprintf('\nCreated %s  (%.2f MB)\n', fullfile(pwd,[cfg.folder '.zip']), d.bytes/1e6);
if d.bytes > 20e6
    fprintf('Larger than 20 MB: upload to Google Drive / OneDrive and e-mail the link.\n');
end
winopen(pwd);    % opens the folder so you can drag the zip into your e-mail
