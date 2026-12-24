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

function testSmallCropsAcrossWidths(testCase)
    output = testCase.TestData.output;
    input = fullfile(fileparts(output), 'synthetic.png');
    message = repmat(testCase.TestData.text, 1, 2);
    for width = [960 953]
        imwrite(zeros(600, width, 3, 'uint8'), input);
        if width == 960
            lengths = [43 44];
        else
            lengths = 1:60;
        end
        for count = lengths
            text = message(1:count);
            processor = embedText(input, text, output);
            if width == 960
                processor.saveCrop(output, 0.05);
            else
                imwrite(processor.image(284:313, 452:499, :), output);
            end
            verifyEqual(testCase, extractText(output), text, ...
                sprintf('width %d, text length %d', width, count));
        end
    end
end

function testExactStreamBeatsNestedFrame(testCase)
    output = testCase.TestData.output;
    frames = referenceFrames();
    payload = repmat(char(frames(1)), 1, 7);
    text = [wm2Char(payload) 'A'];
    imwrite(zeros(8, 376, 'uint8'), output);
    embedText(output, text, output);
    verifyEqual(testCase, extractText(output), text);
end

function testCropBeatsNestedFrame(testCase)
    output = testCase.TestData.output;
    frames = referenceFrames();
    text = [wm2Char(repmat(char(frames(1)), 1, 7)) 'A'];
    imwrite(zeros(8, 377, 'uint8'), output);
    processor = embedText(output, text, output);
    imwrite(processor.image(:, 1:376), output);
    verifyEqual(testCase, extractText(output), text);
end

function testCropNarrowerThanHeader(testCase)
    output = testCase.TestData.output;
    for channels = [1 3]
        imwrite(zeros(1007, 401, channels, 'uint8'), output);
        processor = embedText(output, 'Hello world', output);
        width = 20;
        if channels == 3
            width = 10;
        end
        for height = [100 300 1000]
            imwrite(processor.image(8:7+height, 4:3+width, :), output);
            verifyEqual(testCase, extractText(output), 'Hello world');
        end
    end
end

function testInvalidEmbeddingInputs(testCase)
    output = testCase.TestData.output;
    input = fullfile(fileparts(output), 'synthetic.png');
    imwrite(zeros(8, 8, 'uint8'), input);
    verifyError(testCase, @() embedText(input, repmat('A', 1, 256), output), ...
        'RepetitiveInk:InvalidText');
    verifyError(testCase, @() embedText(input, char(128), output), 'RepetitiveInk:InvalidText');
    verifyError(testCase, @() embedText(input, 'long', output), 'RepetitiveInk:ImageTooSmall');
    verifyError(testCase, @() embedText(input, 'U', [output '.jpg']), 'RepetitiveInk:LossyOutput');
    processor = WatermarkProcessor(input);
    verifyError(testCase, @() processor.saveCrop(output, 0.01), 'RepetitiveInk:EmptyCrop');

    frames = referenceFrames();
    header = char(frames(1));
    collision = wm2Char([header(1:24) '00000101' '000']);
    verifyError(testCase, @() embedText(input, collision, output), 'RepetitiveInk:MarkerCollision');
end

function testIndexedImages(testCase)
    output = testCase.TestData.output;
    input = fullfile(fileparts(output), 'indexed.png');
    imwrite(repmat(uint8([0 1]), 8, 8), [1 0 0; 0 1 0], input);
    verifyError(testCase, @() WatermarkProcessor(input), 'RepetitiveInk:IndexedImage');
    verifyError(testCase, @() extractText(input), 'RepetitiveInk:IndexedImage');
end

function testLegacyPeriodBounds(testCase)
    data = testCase.TestData;
    path = fullfile(data.assets, 'output5.tif');
    verifyEqual(testCase, wm2Char(extractWatermark(path, uint16(308), data.marker)), data.text);
    verifyError(testCase, @() extractWatermark(path, intmax('uint64'), data.marker), ...
        'RepetitiveInk:NoWatermark');
end

function testEndpointPeriod(testCase)
    output = testCase.TestData.output;
    imwrite(zeros(65, 94, 'uint8'), output);
    embedText(output, 'U', output);
    verifyEqual(testCase, detectPeriod(output), 47);
end

function testFrameVectors(testCase)
    output = testCase.TestData.output;
    frames = referenceFrames();
    texts = {'U', ' U '};
    for k = 1:numel(texts)
        bits = char(frames(k)) == '1';
        imwrite(uint8(bits), output);
        verifyEqual(testCase, extractText(output), texts{k});
        imwrite(zeros(size(bits), 'uint8'), output);
        processor = embedText(output, texts{k}, output);
        verifyEqual(testCase, logical(processor.image), bits);
    end
end

function frames = referenceFrames()
    frames = readlines(fullfile(fileparts(mfilename('fullpath')), 'frame-v1.txt'), ...
        'EmptyLineRule', 'skip');
end

function testSparseMarkedRowsAndUniformImage(testCase)
    output = testCase.TestData.output;
    imwrite(zeros(256, 16, 'uint8'), output);
    verifyError(testCase, @() extractText(output), 'RepetitiveInk:NoWatermark');

    imwrite(zeros(2, 47, 'uint8'), output);
    processor = embedText(output, 'U', output);
    pixels = zeros(1000, 47, 'uint8');
    pixels(500:501, :) = processor.image;
    imwrite(pixels, output);
    verifyError(testCase, @() extractText(output), 'RepetitiveInk:NoWatermark');
end

function testRejectsUint16Tiff(testCase)
    output = testCase.TestData.output;
    imwrite(zeros(16, 47, 'uint16'), output);
    verifyError(testCase, @() extractText(output), 'RepetitiveInk:UnsupportedImage');
end

function testSharedCropsAndNoise(testCase)
    output = testCase.TestData.output;
    folder = fullfile(fileparts(mfilename('fullpath')), 'fixtures');
    cases = jsondecode(fileread(fullfile(folder, 'frames.json')));
    for k = 1:numel(cases)
        fixture = cases(k);
        file = fopen(fullfile(folder, [fixture.name '.bits']), 'rb');
        closeFile = onCleanup(@() fclose(file));
        packed = fread(file, inf, '*uint8').';
        clear closeFile
        bits = zeros(8, numel(packed), 'uint8');
        for bit = 1:8
            bits(bit, :) = bitget(packed, 9-bit);
        end
        bits = bits(1:3*fixture.width*fixture.height);
        pixels = permute(reshape(bits, 3, fixture.width, fixture.height), [3 2 1]);
        imwrite(pixels, output);
        if isempty(fixture.text)
            verifyError(testCase, @() extractText(output), 'RepetitiveInk:NoWatermark');
        else
            verifyEqual(testCase, extractText(output), fixture.text, fixture.name);
        end
    end
end

function testCropBelowTwoFrameBound(testCase)
    frames = referenceFrames();
    pixels = permute(reshape(uint8(char(frames(3)) == '1'), 3, 10, 3), [3 2 1]);
    output = testCase.TestData.output;
    imwrite(pixels, output);
    verifyError(testCase, @() extractText(output), 'RepetitiveInk:NoWatermark');
end

function testOpaqueRgbaPngRoundTrip(testCase)
    output = testCase.TestData.output;
    input = fullfile(fileparts(output), 'rgba.png');
    imwrite(zeros(16, 64, 3, 'uint8'), output);
    processor = embedText(output, 'Hello world', output);
    alpha = repmat(uint8(255), 16, 64);
    imwrite(processor.image, input, 'Alpha', alpha);
    verifyEqual(testCase, extractText(input), 'Hello world');
    embedText(input, 'U', output);
    verifyEqual(testCase, extractText(output), 'U');
    alpha(1) = 254;
    imwrite(processor.image, input, 'Alpha', alpha);
    verifyError(testCase, @() extractText(input), 'RepetitiveInk:UnsupportedImage');
end

function testLegacyRejectsSparseMarkedRows(testCase)
    output = testCase.TestData.output;
    marker = '1110001';
    pixels = zeros(1000, 56, 'uint8');
    pixels(500:501, :) = repmat(uint8([marker dec2bin(double('B'), 7)] == '1'), 2, 4);
    imwrite(pixels, output);
    verifyError(testCase, @() extractWatermark(output, 7, marker), 'RepetitiveInk:NoWatermark');
end

function testWidePeriodDetection(testCase)
    output = testCase.TestData.output;
    imwrite(zeros(20, 65536, 3, 'uint8'), output);
    embedText(output, 'U', output);
    verifyEqual(testCase, detectPeriod(output), 47);
end

function testDecoderParametersMatchFormat(testCase)
    root = fileparts(fileparts(mfilename('fullpath')));
    format = fileread(fullfile(root, 'FORMAT.md'));
    vote = fileread(fullfile(root, 'private', 'voteFrame.m'));
    extract = fileread(fullfile(root, 'extractText.m'));
    verifySubstring(testCase, format, '| Minimum agreement | 0.85 |');
    verifySubstring(testCase, format, '| Work budget | `2000000 + 8 * samples` |');
    verifySubstring(testCase, format, '| Vote batch size | 65536 |');
    verifySubstring(testCase, format, '| 4096 |');
    verifySubstring(testCase, vote, 'score >= 0.85');
    verifySubstring(testCase, vote, '1:65536:width');
    verifySubstring(testCase, vote, 'floor(4096/width)');
    verifySubstring(testCase, extract, 'budget = 2000000 + 8*numel(rows)');
end
