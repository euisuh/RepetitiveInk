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

function testSyncCollisionSurvivesCrop(testCase)
    output = testCase.TestData.output;
    imwrite(zeros(64, 160, 'uint8'), output);
    processor = embedText(output, 'hxkM', output);
    processor.saveCrop(output, 0.5);
    verifyEqual(testCase, extractText(output), 'hxkM');
end

function testExactFrameBeatsChecksumCollision(testCase)
    output = testCase.TestData.output;
    expected = 'xkMPLJ''c.4@0)_M9RAA$|5fHFES';
    imwrite(zeros(1, 229, 'uint8'), output);
    embedText(output, expected, output);
    verifyEqual(testCase, extractText(output), expected);
end

function testAmbiguousCropIsRejected(testCase)
    output = testCase.TestData.output;
    blank = zeros(1, 54, 'uint8');
    imwrite(blank, output);
    first = embedText(output, 'U', output);
    second = embedText(output, 'AB', output);
    imwrite([blank; repmat(first.image, 2, 1); repmat(second.image, 2, 1)], output);
    verifyError(testCase, @() extractText(output), 'RepetitiveInk:NoWatermark');
end

function testRotatedFrameAndEndpointPeriod(testCase)
    output = testCase.TestData.output;
    imwrite(zeros(16, 94, 'uint8'), output);
    processor = embedText(output, 'U', output);
    verifyEqual(testCase, detectPeriod(output), 47);
    imwrite(processor.image(:, 26:73), output);
    verifyEqual(testCase, extractText(output), 'U');
end

function testRepeatedInvalidFramesFailPromptly(testCase)
    output = testCase.TestData.output;
    imwrite(zeros(512, 940, 'uint8'), output);
    processor = embedText(output, 'U', output);
    pixels = processor.image(:, 2:end);
    pixels(:, 46:47:end) = bitxor(pixels(:, 46:47:end), uint8(1));
    imwrite(pixels, output);
    started = tic;
    verifyError(testCase, @() extractText(output), 'RepetitiveInk:NoWatermark');
    verifyLessThan(testCase, toc(started), 20);
end

function testUnsupportedInputs(testCase)
    output = testCase.TestData.output;
    png = fullfile(fileparts(output), 'unsupported.png');
    imwrite(zeros(8, 8, 'uint8'), [1 0 0; 0 0 1], png);
    verifyError(testCase, @() embedText(png, 'U', output), 'RepetitiveInk:IndexedImage');
    verifyError(testCase, @() extractText(png), 'RepetitiveInk:IndexedImage');

    imwrite(zeros(8, 8, 3, 'uint8'), png, 'Alpha', zeros(8, 8, 'uint8'));
    verifyError(testCase, @() embedText(png, 'U', output), 'RepetitiveInk:UnsupportedChannels');
    verifyError(testCase, @() detectPeriod(png), 'RepetitiveInk:UnsupportedChannels');
end

function testEmbeddingErrors(testCase)
    output = testCase.TestData.output;
    imwrite(zeros(8, 8, 'uint8'), output);
    verifyError(testCase, @() embedText(output, repmat('U', 1, 256), output), ...
        'RepetitiveInk:InvalidText');
    verifyError(testCase, @() embedText(output, char(128), output), 'RepetitiveInk:InvalidText');
    verifyError(testCase, @() embedText(output, 'Too long', output), 'RepetitiveInk:ImageTooSmall');
    jpg = fullfile(fileparts(output), 'output.jpg');
    verifyError(testCase, @() embedText(output, 'U', jpg), 'RepetitiveInk:LossyOutput');
    processor = embedText(output, 'U', output);
    verifyError(testCase, @() processor.saveCrop(output, 0.01), 'RepetitiveInk:EmptyCrop');
    verifyError(testCase, @() wm2Char('0'), 'RepetitiveInk:InvalidPayloadLength');
end

function testRobustnessArtifacts(testCase)
    results = fileparts(testCase.TestData.output);
    robustness(results);
    report = readtable(fullfile(results, 'robustness_results.csv'));
    clean = report.lsb_flip_probability == 0 & report.row_column_deletion == 0;
    verifyEqual(testCase, report.char_accuracy(clean & report.crop_percent == 100), ones(5, 1));
    verifyEqual(testCase, report.char_accuracy(clean & report.crop_percent == 1), zeros(5, 1));
    verifyTrue(testCase, isfile(fullfile(results, 'robustness.png')));
end
