clc
clear
close all

% Input image lives in assets/ next to this script
assetsDir = fullfile(fileparts(mfilename('fullpath')), 'assets');
imagePath = fullfile(assetsDir, 'input_image.tif');
% Create WatermarkProcessor that injects and extracts the watermark
processor = WatermarkProcessor(imagePath);

% WATERMARK INJECTION
tic; disp('Beginning INJECTION');

% Create watermark
marker = '1010101';
watermarkData = 'Watermark and Copyright by Euisuh John Jeong';
wm = reshape(dec2bin(watermarkData,7)', 1, strlength(watermarkData)*7);

% Inject watermark into image with sequential injection   
processor.inject(wm, marker);

elapsedTime = toc;
disp('Completed INJECTION');
disp(['Elapsed time for inject: ', num2str(elapsedTime), ' seconds']);


% Save Image in different size (crop)
% Original Image
processor.saveImage(fullfile(assetsDir, 'output100.tif'), 100);
% Image with central 50% of both width and height
processor.saveImage(fullfile(assetsDir, 'output50.tif'), 50);
% Image with central 25% of both width and height
processor.saveImage(fullfile(assetsDir, 'output25.tif'), 25);
% Image with central 10% of both width and height
processor.saveImage(fullfile(assetsDir, 'output10.tif'), 10);
% Image with central 5% of bth width and height
processor.saveImage(fullfile(assetsDir, 'output5.tif'), 5);

% WATERMARK EXTRACTION
tic; disp('Beginning EXTRACTION');

% Extract watermark from image
extractedWatermark = extractWatermark(fullfile(assetsDir, 'output25.tif'), strlength(watermarkData)*7, marker);
% Convert watermark to character
watermarkData = wm2Char(extractedWatermark);

elapsedTime = toc;
disp('Completed EXTRACTION');
disp(['Elapsed time for extract: ', num2str(elapsedTime), ' seconds']);

disp(watermarkData);

% WATERMARK DETECTION
disp('Beginning DETECTION');
img = imread(fullfile(assetsDir, 'output50.tif'));
[rows, cols, channels] = size(img);

% Initialize matrices to store the LSB
lsbMatrix = zeros(rows*cols*channels, 1);
lsb_index = 1;

% Iterate through each pixel and extract the LSB for each channel
for row = 1:size(img, 1)
    for col = 1:size(img, 2)
        for channel = 1:size(img, 3)
            pixel = img(row, col, channel);    
            lsbMatrix(lsb_index) = num2str(bitget(pixel, 1));
            lsb_index = lsb_index + 1;
        end
    end
end

mark = lsbMatrix;
[c, lags] = xcorr(mark, 5000);
stem(lags, c);

[pksh, lcsh] = findpeaks(c);
idx = find(pksh > 1e6);

plot(lcsh(idx), pksh(idx), 'o');
ylim([0, 8e5]);
diff(lcsh(idx))
