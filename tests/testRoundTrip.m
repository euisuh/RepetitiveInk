function tests = testRoundTrip
    tests = functiontests(localfunctions);
end

function setupOnce(testCase)
    testCase.TestData.assets = fullfile(fileparts(fileparts(mfilename('fullpath'))), 'assets');
    testCase.TestData.text = 'Watermark and Copyright by Euisuh John Jeong';
    testCase.TestData.marker = '1010101';
end

function setup(testCase)
    folder = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
    testCase.TestData.output = fullfile(folder.Folder, 'output.tif');
end

function testCommittedCrops(testCase)
    data = testCase.TestData;
    for ratio = [100 50 25 10 5]
        path = fullfile(data.assets, sprintf('output%d.tif', ratio));
        bits = extractWatermark(path, 7*numel(data.text), data.marker);
        verifyEqual(testCase, wm2Char(bits), data.text, sprintf('%d%% crop', ratio));
    end
end

function testFramedCrops(testCase)
    data = testCase.TestData;
    processor = embedText(fullfile(data.assets, 'input_image.tif'), data.text, data.output);
    for ratio = [100 50 25 10 5]
        processor.saveImage(data.output, ratio);
        if ratio == 50
            verifyEqual(testCase, detectPeriod(data.output), 348);
        end
        verifyEqual(testCase, extractText(data.output), data.text, sprintf('%d%% crop', ratio));
    end
end

function testMarkerCollisionTextAndSpaces(testCase)
    data = testCase.TestData;
    input = fullfile(fileparts(data.output), 'synthetic.png');
    imwrite(zeros(64, 64, 3, 'uint8'), input);
    processor = embedText(input, ' U ', data.output);
    for ratio = [100 50 25]
        processor.saveImage(data.output, ratio);
        verifyEqual(testCase, extractText(data.output), ' U ', sprintf('%d%% crop', ratio));
    end
    verifyError(testCase, @() processor.inject('1010101', data.marker), ...
        'RepetitiveInk:MarkerCollision');
end

function testLegacyMarkerAtRowStart(testCase)
    data = testCase.TestData;
    imwrite(zeros(16, 105, 3, 'uint8'), data.output);
    processor = WatermarkProcessor(data.output);
    payload = reshape(dec2bin(double(data.text(:)), 7).', 1, []);
    processor.inject(payload, data.marker);
    processor.saveImage(data.output, 100);
    verifyEqual(testCase, extractWatermark(data.output, numel(payload), data.marker), payload);
end

function testMissingPositions(testCase)
    data = testCase.TestData;
    imwrite(zeros(8, 28, 'uint8'), data.output);
    processor = WatermarkProcessor(data.output);
    payload = '100000110000101000011';
    processor.inject(payload, data.marker);
    imwrite(processor.image(:, 1:14), data.output);
    bits = extractWatermark(data.output, numel(payload), data.marker);
    verifyEqual(testCase, bits, [payload(1:7) repmat('?', 1, 14)]);
    verifyEqual(testCase, wm2Char(bits), 'A??');
end

function testUnmarkedAndCorruptedImages(testCase)
    data = testCase.TestData;
    input = fullfile(data.assets, 'input_image.tif');
    verifyError(testCase, @() extractText(input), 'RepetitiveInk:NoWatermark');
    verifyError(testCase, @() extractWatermark(input, 308, data.marker), ...
        'RepetitiveInk:NoWatermark');

    imwrite(zeros(16, 47, 'uint8'), data.output);
    processor = embedText(data.output, 'U', data.output);
    processor.image(:, end) = bitxor(processor.image(:, end), uint8(1));
    processor.saveImage(data.output, 100);
    verifyError(testCase, @() extractText(data.output), 'RepetitiveInk:NoWatermark');
end

function testPeriodDetection(testCase)
    path = fullfile(testCase.TestData.assets, 'output50.tif');
    [period, correlation, lags] = detectPeriod(path);
    verifyEqual(testCase, period, 315);
    verifyEqual(testCase, correlation(lags == period), 1, 'AbsTol', 1e-10);
end

function testFrameSpanningRows(testCase)
    output = testCase.TestData.output;
    imwrite(zeros(8, 6, 'uint8'), output);
    embedText(output, 'U', output);
    verifyEqual(testCase, extractText(output), 'U');
end
