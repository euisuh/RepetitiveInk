function [period, correlation, lags] = detectPeriod(inputPath)
    rows = double(readLsbRows(inputPath));
    rows = rows - mean(rows, 2);
    width = size(rows, 2);
    lags = 0:floor(width/2);
    fftLength = 2^nextpow2(2*width-1);
    spectrum = fft(rows, fftLength, 2);
    sums = real(ifft(sum(abs(spectrum).^2, 1)));
    energy = [0 cumsum(sum(rows.^2, 1))];
    scale = sqrt(energy(width-lags+1) .* (energy(end)-energy(lags+1)));
    correlation = sums(lags+1) ./ max(eps, scale);

    peaks = find(correlation(2:end-1) > correlation(1:end-2) & ...
                 correlation(2:end-1) >= correlation(3:end)) + 1;
    period = [];
    if ~isempty(peaks)
        threshold = max(0.5, 0.9 * max(correlation(peaks)));
        peak = find(correlation(peaks) >= threshold, 1);
        if ~isempty(peak)
            period = lags(peaks(peak));
        end
    end
end
