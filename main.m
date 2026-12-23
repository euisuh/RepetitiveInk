% Demonstrate framed text embedding, central cropping and period detection.
root = fileparts(mfilename('fullpath'));
resultsDir = fullfile(root, 'results');
if ~isfolder(resultsDir), mkdir(resultsDir); end
imagePath = fullfile(root, 'assets', 'input_image.tif');
watermark = 'Watermark and Copyright by Euisuh John Jeong';

tic
processor = embedText(imagePath, watermark, fullfile(resultsDir, 'output100.tif'));
fprintf('Embed and save: %.3f seconds\n', toc);
for ratio = [50 25 10 5]
    processor.saveImage(fullfile(resultsDir, sprintf('output%d.tif', ratio)), ratio);
end

tic
disp(extractText(fullfile(resultsDir, 'output25.tif')));
fprintf('Extract: %.3f seconds\n', toc);

[period, correlation, lags] = detectPeriod(fullfile(resultsDir, 'output50.tif'));
visibility = 'on';
if ~usejava('desktop'), visibility = 'off'; end
periodFigure = figure('Visible', visibility);
stem(lags, correlation, '.');
xlabel('Lag (bits)');
ylabel('Normalized row autocorrelation');
if ~isempty(period)
    hold on
    plot(period, correlation(lags == period), 'ro');
    fprintf('Detected period: %d bits\n', period);
end
saveas(periodFigure, fullfile(resultsDir, 'period.png'));
if strcmp(visibility, 'off'), close(periodFigure); end
