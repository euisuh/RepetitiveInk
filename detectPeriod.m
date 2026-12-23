function [period, correlation, lags] = detectPeriod(inputPath)
    rows = readLsbRows(inputPath);
    [height, width] = size(rows);
    lags = 0:floor(width/2);
    fftLength = 2^nextpow2(2*width-1);
    power = zeros(1, fftLength);
    energy = zeros(1, width);
    % Allow for the complex spectrum, FFT temporaries, and real batch arrays.
    batchBudget = 512 * 2^20;
    bytesPerRow = 48*fftLength + 24*width;
    batchSize = max(1, min(32, floor(batchBudget/bytesPerRow)));
    for first = 1:batchSize:height
        batch = double(rows(first:min(first+batchSize-1, height), :));
        batch = batch - mean(batch, 2);
        spectrum = fft(batch, fftLength, 2);
        power = power + sum(abs(spectrum).^2, 1);
        energy = energy + sum(batch.^2, 1);
    end
    sums = real(ifft(power));
    energy = [0 cumsum(energy)];
    scale = sqrt(energy(width-lags+1) .* (energy(end)-energy(lags+1)));
    correlation = sums(lags+1) ./ max(eps, scale);

    peaks = find(correlation(2:end-1) > correlation(1:end-2) & ...
                 correlation(2:end-1) >= correlation(3:end)) + 1;
    if numel(lags) > 1 && correlation(end) > correlation(end-1)
        peaks(end+1) = numel(lags);
    end
    period = [];
    if ~isempty(peaks)
        threshold = max(0.5, 0.9 * max(correlation(peaks)));
        peak = find(correlation(peaks) >= threshold, 1);
        if ~isempty(peak)
            period = lags(peaks(peak));
        end
    end
end
