% Robustness of the LSB repetition watermark to central cropping.
% Metric per crop level: character accuracy = 1 - editDistance(extracted, original) / length(original),
% clipped to [0, 1]. 1.0 means the watermark text was recovered exactly.
% Usage (from the repo root): matlab -batch "robustness"
% Writes results/robustness_results.csv. Numbers exist only after this script has been run.
clc; clear; close all;

root = fileparts(mfilename('fullpath'));
imagePath = fullfile(root, 'assets', 'input_image.tif');
marker = '1010101';
watermarkData = 'Watermark and Copyright by Euisuh John Jeong';
wm = reshape(dec2bin(watermarkData, 7)', 1, strlength(watermarkData)*7);

processor = WatermarkProcessor(imagePath);
processor.inject(wm, marker);

cropLevels = [100 50 25 10 5];   % percent of width and height kept (central crop)
accuracy = zeros(numel(cropLevels), 1);
recovered = strings(numel(cropLevels), 1);

for k = 1:numel(cropLevels)
    tmpFile = [tempname '.tif'];
    processor.saveImage(tmpFile, cropLevels(k));
    try
        bits = extractWatermark(tmpFile, strlength(watermarkData)*7, marker);
        recoveredText = wm2Char(bits);
    catch
        recoveredText = '';   % extraction failed on this crop: counts as 0 accuracy
    end
    delete(tmpFile);
    recovered(k) = string(recoveredText);
    accuracy(k) = max(0, 1 - levenshtein(char(recoveredText), watermarkData) / length(watermarkData));
    fprintf('crop %3d%%: accuracy %.4f  recovered "%s"\n', cropLevels(k), accuracy(k), recoveredText);
end

resultsDir = fullfile(root, 'results');
if ~exist(resultsDir, 'dir'), mkdir(resultsDir); end
T = table(cropLevels(:), accuracy, recovered, 'VariableNames', {'crop_percent', 'char_accuracy', 'recovered_text'});
writetable(T, fullfile(resultsDir, 'robustness_results.csv'));
disp(T);

function d = levenshtein(a, b)
    m = length(a); n = length(b);
    prev = 0:n;
    for i = 1:m
        cur = [i zeros(1, n)];
        for j = 1:n
            cur(j+1) = min([prev(j+1)+1, cur(j)+1, prev(j) + (a(i) ~= b(j))]);
        end
        prev = cur;
    end
    d = prev(n+1);
end
