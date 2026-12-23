function robustness(resultsDir)
% Seeded crop and LSB noise benchmark. Call robustness from the repo root.
root = fileparts(mfilename('fullpath'));
if nargin == 0, resultsDir = fullfile(root, 'results'); end
if ~isfolder(resultsDir), mkdir(resultsDir); end
imagePath = fullfile(root, 'assets', 'input_image.tif');
watermarkData = 'Watermark and Copyright by Euisuh John Jeong';
tmpFile = [tempname '.tif'];
cleanup = onCleanup(@() deleteIfPresent(tmpFile));
processor = embedText(imagePath, watermarkData, tmpFile);
random = RandStream('mt19937ar', 'Seed', 42);

cropLevels = [100 50 25 10 5 3 2 1];
flipRates = [0 0.001 0.01 0.05];
% The final condition deletes rows and columns instead of flipping LSBs.
trials = 5;
conditions = numel(flipRates) + 1;
[crop, condition, trial] = ndgrid(cropLevels, 1:conditions, 1:trials);
flipRate = [flipRates 0];
flipRate = reshape(flipRate(condition), [], 1);
deleted = condition(:) == conditions;
accuracy = zeros(numel(crop), 1);
recovered = strings(numel(crop), 1);
exact = false(numel(crop), 1);
[height, width, ~] = size(processor.image);

for t = 1:trials
    for k = 1:numel(cropLevels)
        kept = round(cropLevels(k) * [height width] / 100);
        top = randi(random, height-kept(1)+1);
        left = randi(random, width-kept(2)+1);
        patch = processor.image(top:top+kept(1)-1, left:left+kept(2)-1, :);
        for c = 1:conditions
            index = sub2ind(size(crop), k, c, t);
            distorted = patch;
            if deleted(index)
                keepRows = deletionMask(random, kept(1));
                keepColumns = deletionMask(random, kept(2));
                distorted = patch(keepRows, keepColumns, :);
            elseif flipRate(index) > 0
                flips = rand(random, size(patch)) < flipRate(index);
                distorted = bitxor(patch, uint8(flips));
            end
            imwrite(distorted, tmpFile);
            try
                text = extractText(tmpFile);
            catch exception
                if ~strcmp(exception.identifier, 'RepetitiveInk:NoWatermark')
                    rethrow(exception);
                end
                text = '';
            end
            recovered(index) = string(text);
            exact(index) = strcmp(text, watermarkData);
            accuracy(index) = max(0, 1 - levenshtein(text, watermarkData) / numel(watermarkData));
        end
    end
end

T = table(crop(:), accuracy, recovered, flipRate, deleted, trial(:), exact, ...
    'VariableNames', {'crop_percent', 'char_accuracy', 'recovered_text', ...
    'lsb_flip_probability', 'row_column_deletion', 'trial', 'exact'});
writetable(T, fullfile(resultsDir, 'robustness_results.csv'));

rate = mean(reshape(exact, numel(cropLevels), conditions, trials), 3);
visibility = 'on';
if ~usejava('desktop'), visibility = 'off'; end
chart = figure('Visible', visibility);
plot(cropLevels, rate, '-o');
set(gca, 'XScale', 'log', 'XTick', sort(cropLevels));
xlabel('Width and height kept (%)');
ylabel('Exact recovery rate');
ylim([0 1.05]);
legend('No distortion', '0.1% LSB flips', '1% LSB flips', '5% LSB flips', ...
    '10% row and column deletion', 'Location', 'best');
saveas(chart, fullfile(resultsDir, 'robustness.png'));
if strcmp(visibility, 'off'), close(chart); end
end

function keep = deletionMask(random, count)
    keep = true(1, count);
    keep(randperm(random, count, round(0.1*count))) = false;
end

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

function deleteIfPresent(path)
    if isfile(path), delete(path); end
end
