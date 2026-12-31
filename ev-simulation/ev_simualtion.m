%% EV Vehicle Parameters
run(fullfile('C:\path\to\folder','vehicle_parameters.m'))
cd('C:\path\to\folder')                  % change current folder
% or
addpath('C:\path\to\folder')             % add folder to MATLAB path
savepath                                 % optional: make persistent
pwd             % show current folder
dir              % list files in current folder
which vehicle_parameters.m   % shows path or 'not found'

% Vehicle
mass = 1500;              % kg
wheel_radius = 0.30;      % m
Cd = 0.29;                % aerodynamic drag coefficient
Af = 2.2;                 % frontal area, m^2
Crr = 0.012;              % rolling resistance coefficient
rho = 1.225;              % air density, kg/m^3
g = 9.81;                 % gravitational acceleration, m/s^2

% Battery
battery_voltage = 400;    % V
battery_capacity = 60;   % Ah
initial_SOC = 90;         % %

% Motor
motor_power = 75000;     % W
motor_peak_torque = 250; % Nm
motor_max_speed = 12000; % rpm

% Transmission
gear_ratio = 9;
transmission_efficiency = 0.95;
ss